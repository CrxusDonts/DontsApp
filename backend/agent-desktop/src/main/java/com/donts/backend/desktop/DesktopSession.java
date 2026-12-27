package com.donts.backend.desktop;

import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.infrastructure.engine.durable.DurableTurns;
import com.donts.backend.agent.infrastructure.engine.durable.MainTurn;
import com.donts.backend.desktop.Conversation.Input;
import com.donts.backend.desktop.Conversation.Turn;
import com.donts.backend.desktop.DesktopEngine.Binding;
import com.donts.backend.desktop.DesktopEngine.Credentials;
import com.donts.backend.desktop.DesktopMainTurn.Command;
import com.donts.backend.desktop.mcp.DesktopMcp;
import com.donts.backend.desktop.workspace.WorkspaceTools.CommandMode;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableRuntime;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.TurnReceipt;
import io.agentscope.durable.SessionBackend;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.function.Consumer;
import java.util.function.Function;
import lombok.Getter;

/** 会话只在原账号和项目重新授权后启动，主回答和后台续跑由同一个 Durable 主线程串行执行。 */
final class DesktopSession implements AutoCloseable {
  /** 由账户私有目录持有的会话投影。 */
  @Getter private final DesktopJournal journal;

  /** 本会话的模型和项目访问授权。 */
  @Getter private final DesktopTaskBindings bindings;

  /** 由 AgentScope 管理检查点和作业的 SQLite 存储。 */
  private final SessionBackend backend;

  /** 两端共用的主线程准入。 */
  private final DurableTurns main;

  /** 当前会话的只读后台能力。 */
  @Getter private final DesktopDelegation delegation;

  /** 此会话内唯一的执行宿主。 */
  private final DurableRuntime runtime;

  /** 全部后台任务重新授权前，允许用户在不启动调度器的情况下停止它们。 */
  private boolean started;

  /** 主动关闭时保持安全的中断点。 */
  @Getter private volatile boolean closed;

  DesktopSession(
      DesktopStore store,
      Conversation before,
      DesktopEngine engine,
      Consumer<Map<String, Object>> output,
      DesktopMemory memory,
      Function<Input, CommandMode> verifyGrant) {
    journal = new DesktopJournal(store, output, before);
    bindings = new DesktopTaskBindings(journal, engine, memory, verifyGrant);
    backend = DesktopState.open(store.directory(), before.id());
    delegation = new DesktopDelegation(backend, journal, bindings.getActive(), this::afterProgress);
    try {
      DesktopMainTurn adapter = new DesktopMainTurn(backend, this, engine);
      main =
          DurableTurns.open(
              backend, new SessionKey("desktop", before.id()), DesktopMainTurn.DEFINITION);
      runtime =
          adapter
              .runtimeBuilder(List.of(delegation.getJobs()))
              .parallelism(5)
              .leaseDuration(Duration.ofSeconds(5))
              .pollInterval(Duration.ofMillis(200))
              .onError(
                  (key, error) ->
                      System.getLogger(DesktopSession.class.getName())
                          .log(
                              System.Logger.Level.WARNING,
                              "Desktop runtime failure: "
                                  + (error instanceof DurableException failure
                                      ? failure.code().name()
                                      : error.getClass().getSimpleName())))
              .build();
    } catch (RuntimeException error) {
      backend.close();
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
  }

  boolean busy() {
    return journal.current().turns().stream().anyMatch(Turn::live);
  }

  /** 尚未授权的冷会话不占执行名额。后台有结果等待接续时，名额仍归原会话。 */
  synchronized boolean executing() {
    if (bindings.getActive().isEmpty()) {
      return false;
    }
    List<Turn> turns = journal.current().turns();
    if (!started
        || turns.stream()
            .flatMap(turn -> turn.children().stream())
            .anyMatch(DesktopChildReport::running)) {
      return true;
    }
    LocalRun run = bindings.current();
    return run != null ? !run.approvals().parked() : turns.stream().anyMatch(Turn::ready);
  }

  synchronized void send(
      Input input, String key, CommandMode mode, DesktopMcp mcp, Consumer<String> accepted) {
    // 用户消息与刚到达的完成通知共用下面的准入锁，不允许两个可见主回合交错。
    if (journal.current().turns().stream().anyMatch(turn -> turn.active() || turn.ready())) {
      throw new DesktopFailure(DesktopFailure.BUSY);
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
        run.finish(null, DesktopFailure.modelError(failure), () -> accepted.accept(turn.taskId()));
      } finally {
        bindings.release(turn.taskId());
      }
      return;
    }
    // prepare 与这里持有同一把会话锁，模型和工具事件不可能先于受理回执。
    accepted.accept(turn.taskId());
  }

  synchronized Map<String, ?> resume(String provider, String model, String key, DesktopMcp mcp) {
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
      return DesktopTaskBindings.target(waiting.get());
    }
    List<Turn> live = journal.current().turns().stream().filter(Turn::live).toList();
    if (!started && !live.isEmpty()) {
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
        delegation.recover(bindings.getActive().get(turn.taskId()).run());
        if (!turn.active()) {
          afterProgress(turn.taskId());
        }
      }
      start();
    }
    return Map.of("taskIds", live.stream().map(Turn::taskId).toList());
  }

  synchronized void decide(LocalRun run, String id, boolean approved) {
    if (closed || !started || run != bindings.current()) {
      throw new DesktopFailure(DesktopFailure.EXPIRED);
    }
    if (approved) {
      bindings.verify(run);
    }
    // prepare 进入同一把会话锁。先确保 Durable 能重读决定，再提交 agent.db。
    // 若两步之间退出，恢复时没有已提交的决定，原操作仍须审批。
    try {
      TurnReceipt receipt =
          main.admission(run.getOperationId())
              .orElseThrow(() -> new DesktopFailure(DesktopFailure.EXPIRED));
      run.approvals()
          .decide(
              id,
              approved,
              () ->
                  main.notifyDecision(
                      receipt, "decision:" + UUID.randomUUID(), run.turn().ordinal()));
    } catch (DurableException failure) {
      throw new DesktopFailure(
          switch (failure.code()) {
            case CONFLICT, NOT_FOUND -> DesktopFailure.EXPIRED;
            default -> DesktopFailure.STORAGE;
          });
    }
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

  synchronized Map<String, ?> cancelChild(String taskId, String childId) {
    Turn turn = journal.current().turn(taskId);
    delegation.cancel(bindings.control(turn), childId, !started);
    if (started || !journal.current().turn(taskId).live()) {
      afterProgress(taskId);
    }
    return started ? Map.of() : startWhenReady();
  }

  synchronized Map<String, ?> cancel(String taskId, String operationId) {
    Turn turn = journal.current().turn(taskId);
    if (!turn.live() || !operationId.equals(turn.operation())) {
      throw new DesktopFailure(DesktopFailure.EXPIRED);
    }
    LocalRun run = bindings.control(turn);
    if (turn.active() && run.cancel()) {
      main.cancel(operationId);
      if (!started) {
        run.finish(null, DesktopFailure.CANCELLED, () -> bindings.release(taskId));
      }
    } else if (run.turn().live()) {
      // 保留已交付的原回答。即使完成通知已排队，回执也不得再唤醒主任务。
      run.detach();
      stopWake(run.turn());
      main.cancel(run.turn().wakeOperation());
    }
    delegation.stopChildren(turn);
    return started ? Map.of() : startWhenReady();
  }

  synchronized Binding prepare(Command cmd, MainTurn execution) {
    if (closed) {
      return null;
    }
    Binding binding = bindings.getActive().get(cmd.taskId());
    Turn turn = journal.current().turn(cmd.taskId());
    if (cmd.operationId().equals(turn.operation())) {
      if (!turn.active()) {
        return null;
      }
      if (binding == null) {
        throw new DurableException(
            DurableException.Code.UNAVAILABLE, "Missing desktop authorization");
      }
      return binding;
    }
    if (binding == null
        || !turn.operation().equals(cmd.wakeFrom())
        || !turn.ready()
        || !turn.wakeOperation().equals(cmd.operationId())) {
      return null;
    }
    // 已变更的工作区不能继承旧授权，停止意图和失租优先于续跑。
    if (execution.settling()
        || execution.verifyControl().cancellationRequested()
        || !binding.run().keepWorking()) {
      stopWake(turn);
      return null;
    }
    try {
      return bindings.wake(turn, binding);
    } catch (DesktopFailure error) {
      Turn latest = journal.current().turn(cmd.taskId());
      if (latest.active()) {
        new LocalRun(journal, latest, CommandMode.NONE).finish(null, error.getMessage(), () -> {});
      } else {
        stopWake(latest);
      }
      return null;
    }
  }

  private void stopWake(Turn turn) {
    journal.dismiss(turn);
    bindings.release(turn.taskId());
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
    if (!closed) {
      LocalRun run = bindings.current();
      if (run != null
          && cmd.taskId().equals(run.lease().taskId())
          && cmd.operationId().equals(run.getOperationId())) {
        run.approvals().publish();
      }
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
