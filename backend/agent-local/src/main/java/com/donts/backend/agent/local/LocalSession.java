package com.donts.backend.agent.local;

import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.infrastructure.engine.durable.DurableTurns;
import com.donts.backend.agent.infrastructure.engine.durable.MainTurn;
import com.donts.backend.agent.local.Conversation.Input;
import com.donts.backend.agent.local.Conversation.Turn;
import com.donts.backend.agent.local.LocalEngine.Binding;
import com.donts.backend.agent.local.LocalEngine.Credentials;
import com.donts.backend.agent.local.LocalMainTurn.Command;
import com.donts.backend.agent.local.mcp.LocalMcp;
import com.donts.backend.agent.local.workspace.WorkspaceTools.CommandMode;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableRuntime;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.TurnReceipt;
import io.agentscope.durable.SessionBackend;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.function.Consumer;
import java.util.function.Function;
import lombok.Getter;

/** 会话只在原账号和项目重新授权后启动，主回答和后台续跑由同一个 Durable 主线程串行执行。 */
final class LocalSession implements AutoCloseable {
  /** 由账户私有目录持有的会话投影。 */
  private final LocalJournal journal;

  /** 本会话的模型和项目访问授权。 */
  private final LocalTaskBindings bindings;

  /** 由 AgentScope 管理检查点和作业的 SQLite 存储。 */
  private final SessionBackend backend;

  /** 两端共用的主线程准入。 */
  private final DurableTurns main;

  /** 当前会话的只读后台能力。 */
  private final LocalDelegation delegation;

  /** 此会话内唯一的执行宿主。 */
  private final DurableRuntime runtime;

  /** 全部后台任务重新授权前，允许用户在不启动调度器的情况下停止它们。 */
  private boolean started;

  /** 主动关闭时保持安全的中断点。 */
  @Getter private volatile boolean closed;

  LocalSession(
      LocalStore store,
      Conversation before,
      LocalEngine engine,
      Consumer<Map<String, Object>> output,
      LocalMemory memory,
      Function<Input, CommandMode> verifyGrant) {
    journal = new LocalJournal(store, output, before);
    bindings = new LocalTaskBindings(journal, engine, memory, verifyGrant);
    backend = LocalState.open(store.directory(), before.id());
    try {
      delegation = new LocalDelegation(backend, journal, bindings.getActive(), this::afterProgress);
      LocalMainTurn adapter = new LocalMainTurn(backend, this, engine, bindings, delegation);
      main =
          DurableTurns.open(
              backend,
              new SessionKey(Conversation.OWNER_ID, before.id()),
              LocalMainTurn.DEFINITION);
      runtime = adapter.runtime();
    } catch (RuntimeException error) {
      backend.close();
      throw new LocalFailure(LocalFailure.STORAGE);
    }
  }

  Conversation current() {
    return journal.current();
  }

  /** 按会话、回合、业务账本的次序读取，避免先收到唤醒再被上一轮的快照覆盖。 */
  synchronized void snapshot(Consumer<Map<String, Object>> reply) {
    LocalRun run = bindings.current();
    if (run == null) {
      journal.snapshot(null, bindings.unbound(), reply);
    } else {
      synchronized (run) {
        journal.snapshot(run, bindings.unbound(), reply);
      }
    }
  }

  boolean busy() {
    return journal.current().turns().stream().anyMatch(Turn::live);
  }

  /** 尚未授权的冷会话不占执行名额。后台有结果等待接续时，名额仍归原会话。 */
  synchronized boolean executing() {
    if (!started || bindings.getActive().isEmpty()) {
      return false;
    }
    List<Turn> turns = journal.current().turns();
    if (turns.stream()
        .flatMap(turn -> turn.children().stream())
        .anyMatch(LocalChildReport::running)) {
      return true;
    }
    LocalRun run = bindings.current();
    return run != null ? !run.approvals().parked() : turns.stream().anyMatch(Turn::ready);
  }

  synchronized void send(
      Input input, String key, CommandMode mode, LocalMcp mcp, Consumer<String> accepted) {
    // 用户消息与刚到达的完成通知共用下面的准入锁，不允许两个可见主回合交错。
    if (bindings.unbound().isPresent()
        || journal.current().turns().stream().anyMatch(turn -> turn.active() || turn.ready())) {
      throw new LocalFailure(LocalFailure.BUSY);
    }
    Turn turn = journal.admit(input).last();
    LocalRun run = new LocalRun(journal, turn, mode);
    try {
      bindings.attach(run, new Credentials(key, mcp));
      submit(turn);
      start();
    } catch (RuntimeException failure) {
      // 用户消息一经落盘就有且仅有一个成功受理号。后续启动失败属于这次任务的结果。
      try {
        run.finish(null, LocalFailure.modelError(failure), () -> accepted.accept(turn.taskId()));
      } finally {
        bindings.release(turn.taskId());
      }
      return;
    }
    // prepare 与这里持有同一把会话锁，模型和工具事件不可能先于受理回执。
    accepted.accept(turn.taskId());
  }

  synchronized Map<String, ?> resume(String provider, String model, String key, LocalMcp mcp) {
    bindings.restore(provider, model, new Credentials(key, mcp));
    return startWhenReady();
  }

  private void start() {
    if (!started) {
      runtime.start();
      started = true;
    }
  }

  private Map<String, ?> startWhenReady() {
    Optional<Turn> waiting = bindings.unbound();
    if (waiting.isPresent()) {
      return LocalTaskBindings.target(waiting.get());
    }
    List<Turn> live = journal.current().turns().stream().filter(Turn::live).toList();
    if (!live.isEmpty()) {
      if (!started) {
        restoreAdmissions(live);
      }
      delegation.recoverReads();
      start();
    }
    return Map.of("taskIds", live.stream().map(Turn::taskId).toList());
  }

  private void restoreAdmissions(List<Turn> live) {
    // 用户消息可能已落盘，但进程在 Durable 受理前退出。先恢复主队首，再接收任何旧批次的通知。
    for (Turn turn : live) {
      if (turn.active()) {
        TurnReceipt receipt = submit(turn);
        if (Conversation.AWAITING.equals(turn.status())) {
          // 重建预览或接上已保存的决定。唤醒本身永远不代表用户批准。
          main.notifyDecision(receipt, "attach:" + UUID.randomUUID(), turn.ordinal());
        }
      }
    }
    for (Turn turn : live) {
      delegation.recoverAdmissions(bindings.getActive().get(turn.taskId()).run());
      if (!turn.active()) {
        afterProgress(turn.taskId());
      }
    }
  }

  synchronized void decide(String taskId, String operationId, String id, boolean approved) {
    LocalRun run = bindings.current(taskId, operationId);
    if (closed || !started || run == null) {
      throw new LocalFailure(LocalFailure.EXPIRED);
    }
    if (approved) {
      bindings.verify(run);
    }
    // prepare 进入同一把会话锁。先确保 Durable 能重读决定，再提交 agent.db。
    // 若两步之间退出，恢复时没有已提交的决定，原操作仍须审批。
    try {
      TurnReceipt receipt =
          main.admission(run.getOperationId())
              .orElseThrow(() -> new LocalFailure(LocalFailure.EXPIRED));
      run.approvals()
          .decide(
              id,
              approved,
              () ->
                  main.notifyDecision(
                      receipt, "decision:" + UUID.randomUUID(), run.turn().ordinal()));
    } catch (DurableException failure) {
      throw new LocalFailure(
          switch (failure.code()) {
            case CONFLICT, NOT_FOUND -> LocalFailure.EXPIRED;
            default -> LocalFailure.STORAGE;
          });
    }
  }

  synchronized void steer(String taskId, String childId, String operationId, String content) {
    delegation.steer(taskId, childId, operationId, content);
  }

  private TurnReceipt submit(Turn turn) {
    return main.submit(new Command(turn.taskId(), turn.operation(), turn.wakeFrom()));
  }

  /** 同一目标本次派出的分工全部落定后才提交一次。Durable 校验受理号与输入一致性。 */
  private synchronized void afterProgress(String taskId) {
    if (closed) {
      return;
    }
    Turn turn = journal.current().turn(taskId);
    if (!turn.live()) {
      bindings.release(taskId);
    } else if (turn.ready() && bindings.getActive().containsKey(taskId)) {
      String id = turn.wakeOperation();
      main.submit(new Command(taskId, id, turn.operation()));
    }
  }

  synchronized Map<String, ?> cancelChild(String taskId, String childId, boolean slotAvailable) {
    Turn turn = journal.current().turn(taskId);
    delegation.cancel(bindings.control(turn), childId, !started);
    if (started || !journal.current().turn(taskId).live()) {
      afterProgress(taskId);
    }
    return afterCancel(slotAvailable);
  }

  synchronized Map<String, ?> cancel(String taskId, String operationId, boolean slotAvailable) {
    Turn turn = journal.current().turn(taskId);
    if (!turn.live() || !operationId.equals(turn.operation())) {
      throw new LocalFailure(LocalFailure.EXPIRED);
    }
    LocalRun run = bindings.control(turn);
    if (turn.active() && run.cancel()) {
      main.cancel(operationId);
      if (!started) {
        run.finish(null, LocalFailure.CANCELLED, () -> bindings.release(taskId));
      }
    } else if (run.turn().live()) {
      // 保留已交付的原回答。即使完成通知已排队，回执也不得再唤醒主任务。
      run.detach();
      bindings.dismiss(run.turn());
      main.cancel(run.turn().wakeOperation());
    }
    delegation.stopChildren(turn);
    return afterCancel(slotAvailable);
  }

  /** 冷态取消可能移除最后一个待授权目标。名额已满时只接受停止，不越过上限启动其余工作。 */
  private Map<String, ?> afterCancel(boolean slotAvailable) {
    if (started) {
      return Map.of();
    }
    if (!slotAvailable) {
      bindings.close();
    }
    return startWhenReady();
  }

  synchronized Binding prepare(Command cmd, MainTurn execution) {
    // 只有本会话受理的主线程能取得模型和项目授权，任务号本身不是凭据。
    if (!main.thread().equals(execution.lease().thread())) {
      throw new DurableException(
          DurableException.Code.INVALID, "Unexpected local execution thread");
    }
    return closed ? null : bindings.prepare(cmd, execution);
  }

  /**
   * 业务回执已落盘，仍持有原主回合的框架租约。
   * 分工若先于主答完成，在释放租约前幂等入队。交接失败时 Durable 可重新领取并仅补交接。
   */
  synchronized Optional<MainTurn.Result> settle(Command cmd) {
    if (closed) {
      return Optional.empty();
    }
    Turn turn = journal.current().turn(cmd.taskId());
    if (!cmd.operationId().equals(turn.operation())) {
      return Optional.of(new MainTurn.Result(TaskStatus.CANCELLED, null, 0));
    }
    TaskStatus status = turn.taskStatus();
    if (status == TaskStatus.BLOCKED || status == TaskStatus.CANCELLED) {
      delegation.stopChildren(turn);
    }
    afterProgress(cmd.taskId());
    return Optional.of(new MainTurn.Result(status, turn.code(), turn.deadlineMillis()));
  }

  synchronized void publishApproval(Command cmd) {
    LocalRun run = bindings.current(cmd.taskId(), cmd.operationId());
    if (!closed && run != null) {
      run.approvals().publish();
    }
  }

  @Override
  public void close() {
    synchronized (this) {
      if (closed) {
        return;
      }
      closed = true;
    }
    // 停机需要等待主线程归还执行权，不能持有准入锁。
    try {
      bindings.close();
      runtime.close();
    } finally {
      backend.close();
    }
  }
}
