package com.donts.backend.desktop;

import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.domain.task.model.TaskBlockerCode;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.infrastructure.engine.durable.DurableTurns;
import com.donts.backend.agent.infrastructure.engine.durable.MainTurnHarness;
import com.donts.backend.desktop.Conversation.Input;
import com.donts.backend.desktop.Conversation.Turn;
import com.donts.backend.desktop.DesktopEngine.Binding;
import com.donts.backend.desktop.DesktopEngine.Credentials;
import com.donts.backend.desktop.mcp.DesktopMcp;
import com.donts.backend.desktop.workspace.WorkspaceTools.CommandMode;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableRuntime;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.ThreadBinding;
import io.agentscope.durable.DurableTypes.TurnReceipt;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.HarnessContext;
import io.agentscope.durable.SessionBackend;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.Consumer;
import java.util.function.Function;
import lombok.Getter;

/** 会话只在原账号和项目重新授权后启动，主回答和后台续跑由同一个 Durable 主线程串行执行。 */
final class DesktopSession extends MainTurnHarness<DesktopSession.Command> {
  /** 执行定义和检查点版本。 */
  private static final ThreadBinding DEFINITION = new ThreadBinding("donts-local", "1", "1");

  /** 由账户私有目录持有的会话投影。 */
  @Getter private final DesktopJournal journal;

  /** 原任务与临时模型授权。 */
  private final Map<String, Binding> bindings = new ConcurrentHashMap<>();

  /** 由 AgentScope 管理检查点和作业的 SQLite 存储。 */
  private final SessionBackend backend;

  /** 两端共用的主线程准入。 */
  private final DurableTurns main;

  /** 已绑定本机工具的共享模型循环。 */
  private final DesktopEngine engine;

  /** 首次准入、重启及后台唤醒都要核对冻结的项目身份与命令能力。 */
  private final Function<Input, CommandMode> verifyGrant;

  /** 由原有业务策略决定是否加载记忆。 */
  private final DesktopMemory memory;

  /** 当前会话的只读后台能力。 */
  @Getter private final DesktopDelegation delegation;

  /** 此会话内唯一的执行宿主。 */
  private final DurableRuntime runtime;

  /** 全部后台任务重新授权前，允许用户在不启动调度器的情况下停止它们。 */
  private boolean started;

  /** 主动关闭时保持安全的中断点。 */
  private volatile boolean closed;

  /**
   * @param taskId 原业务任务
   * @param operationId 对应用户输入或一次整批唤醒的稳定受理号
   * @param wakeFrom 发起分工的上一轮操作号，用户输入为空
   */
  record Command(String taskId, String operationId, String wakeFrom)
      implements DurableTurns.Command {}

  DesktopSession(
      DesktopStore store,
      Conversation before,
      DesktopEngine engine,
      Consumer<Map<String, Object>> output,
      DesktopMemory memory,
      Function<Input, CommandMode> verifyGrant) {
    super(DEFINITION, Command.class);
    this.engine = engine;
    this.memory = memory;
    this.verifyGrant = verifyGrant;
    journal = new DesktopJournal(store, output, before);
    backend = DesktopState.open(store.directory(), before.id());
    delegation = new DesktopDelegation(backend, journal, bindings, this::afterProgress);
    try {
      main = DurableTurns.open(backend, new SessionKey("desktop", before.id()), DEFINITION);
      runtime =
          DurableRuntime.builder()
              .backend(backend)
              .harness(DEFINITION.harness(), DEFINITION.definitionVersion(), this)
              .harness(delegation.getJobs())
              .allowCompletionWakeups(true)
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

  /** 只有已经交回执行权且没有活跃分工的审批才释放并发名额。 */
  boolean executing() {
    if (journal.current().turns().stream()
        .flatMap(t -> t.children().stream())
        .anyMatch(DesktopChildReport::running)) {
      return true;
    }
    LocalRun run = current();
    return run != null && !run.approvals().parked();
  }

  Optional<Turn> unbound() {
    return journal.current().turns().stream()
        .filter(Turn::live)
        .filter(t -> !bindings.containsKey(t.taskId()))
        .findFirst();
  }

  LocalRun current() {
    Turn turn = journal.current().last();
    Binding binding = bindings.get(turn.taskId());
    return turn.active()
            && binding != null
            && turn.operation().equals(binding.run().getOperationId())
        ? binding.run()
        : null;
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
      bindings.put(turn.taskId(), engine.bind(run, journal.current(), key, memory, mcp));
      submit(turn);
      start();
    } catch (RuntimeException failure) {
      bindings.remove(turn.taskId());
      // 用户消息一经落盘就有且仅有一个成功受理号。后续启动失败属于这次任务的结果。
      run.finish(null, DesktopFailure.modelError(failure), () -> accepted.accept(turn.taskId()));
      return;
    }
    // prepare 与这里持有同一把会话锁，模型和工具事件不可能先于受理回执。
    accepted.accept(turn.taskId());
  }

  synchronized Map<String, ?> resume(String provider, String model, String key, DesktopMcp mcp) {
    Conversation conversation = journal.current();
    String fingerprint = mcp == null ? null : mcp.fingerprint();
    boolean sameModel = false;
    boolean matched = false;
    boolean pending = unbound().isPresent();
    for (Turn turn : conversation.turns()) {
      if (!turn.live()
          || (pending && bindings.containsKey(turn.taskId()))
          || !turn.input().provider().equals(provider)
          || !turn.input().model().equals(model)) {
        continue;
      }
      sameModel = true;
      if (!Objects.equals(turn.input().mcpFingerprint(), fingerprint)) {
        continue;
      }
      matched = true;
      CommandMode mode = verifyGrant.apply(turn.input());
      bindings.computeIfAbsent(
          turn.taskId(),
          id -> engine.bind(new LocalRun(journal, turn, mode), conversation, key, memory, mcp));
    }
    if (!matched) {
      throw new DesktopFailure(sameModel ? "mcp_changed" : DesktopFailure.AUTH);
    }
    return startWhenReady();
  }

  private void start() {
    if (!started) {
      runtime.start();
      started = true;
    }
  }

  private Map<String, ?> startWhenReady() {
    Optional<Turn> waiting = unbound();
    if (waiting.isPresent()) {
      return target(waiting.get());
    }
    List<Turn> live = journal.current().turns().stream().filter(Turn::live).toList();
    if (!started && !live.isEmpty()) {
      // 用户消息可能已落盘，但进程在 Durable 受理前退出。先恢复主队首，再接收任何旧批次的通知。
      for (Turn turn : live) {
        if (turn.active()) {
          TurnReceipt receipt =
              main.submit(new Command(turn.taskId(), turn.operation(), turn.wakeFrom()));
          if (Conversation.AWAITING.equals(turn.status())) {
            // 重建预览或接上已保存的决定。唤醒本身永远不代表用户批准。
            main.notifyDecision(receipt, "attach:" + java.util.UUID.randomUUID(), turn.ordinal());
          }
        }
      }
      for (Turn turn : live) {
        delegation.recover(bindings.get(turn.taskId()).run());
        if (!turn.active()) {
          afterProgress(turn.taskId());
        }
      }
      start();
    }
    return Map.of(
        "taskIds", live.stream().map(Turn::taskId).filter(bindings::containsKey).toList());
  }

  static Map<String, Object> target(Turn turn) {
    return Map.of(
        "resumable",
        true,
        "provider",
        turn.input().provider(),
        "model",
        turn.input().model(),
        "requiresMcp",
        turn.input().mcpFingerprint() != null);
  }

  synchronized void decide(LocalRun run, String id, boolean approved) {
    if (closed || !started || run != current()) {
      throw new DesktopFailure(DesktopFailure.EXPIRED);
    }
    if (approved) {
      verifyGrant.apply(run.turn().input());
    }
    TurnReceipt receipt =
        main.admission(run.getOperationId())
            .orElseThrow(() -> new DesktopFailure(DesktopFailure.EXPIRED));
    run.approvals().decide(id, approved);
    main.notifyDecision(receipt, "decision:" + id, run.turn().ordinal());
  }

  private void submit(Turn turn) {
    main.submit(new Command(turn.taskId(), turn.operation(), turn.wakeFrom()));
  }

  /** 同一目标本次派出的分工全部落定后才提交一次。Durable 校验受理号与输入一致性。 */
  private synchronized void afterProgress(String taskId) {
    if (closed) {
      return;
    }
    Turn turn = journal.current().turn(taskId);
    if (!turn.live()) {
      bindings.remove(taskId);
    } else if (turn.ready() && bindings.containsKey(taskId)) {
      String id = turn.wakeOperation();
      main.submit(new Command(taskId, id, turn.operation()));
    }
  }

  private LocalRun control(Turn turn) {
    Binding binding = bindings.get(turn.taskId());
    return binding == null ? new LocalRun(journal, turn, CommandMode.NONE) : binding.run();
  }

  synchronized Map<String, ?> cancelChild(String taskId, String childId) {
    Turn turn = journal.current().turn(taskId);
    delegation.cancel(control(turn), childId, !started);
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
    LocalRun run = control(turn);
    if (turn.active() && run.cancel()) {
      main.cancel(operationId);
      if (!started) {
        run.finish(null, DesktopFailure.CANCELLED, () -> bindings.remove(taskId));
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

  @Override
  protected void invoke(HarnessContext context, Command cmd, TurnStatus settlement) {
    Binding binding = prepare(cmd, context, settlement);
    if (closed) {
      return;
    }
    if (binding != null) {
      executeMain(context, binding, settlement);
    }
    if (!closed) {
      Turn turn = journal.current().turn(cmd.taskId());
      TaskStatus status =
          cmd.operationId().equals(turn.operation()) ? turn.taskStatus() : TaskStatus.CANCELLED;
      DurableTurns.finish(context, settlement, status, turn.code(), false, turn.deadlineMillis());
      if (binding != null && status == TaskStatus.WAITING_CONFIRMATION) {
        binding.run().approvals().publish();
      }
      afterProgress(cmd.taskId());
    }
  }

  private synchronized Binding prepare(Command cmd, HarnessContext context, TurnStatus settlement) {
    if (closed) {
      return null;
    }
    Binding binding = bindings.get(cmd.taskId());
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
    if (settlement != null
        || context.verifyControl().cancellationRequested()
        || !binding.run().keepWorking()) {
      stopWake(turn);
      return null;
    }
    Credentials credentials = binding.credentials();
    try {
      CommandMode mode = verifyGrant.apply(turn.input());
      binding.run().detach();
      Turn next = journal.wake(turn);
      LocalRun run = new LocalRun(journal, next, mode);
      Binding resumed =
          engine.bind(run, journal.current(), credentials.key(), memory, credentials.mcp());
      bindings.put(next.taskId(), resumed);
      return resumed;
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
    bindings.remove(turn.taskId());
  }

  private void executeMain(HarnessContext context, Binding binding, TurnStatus settlement) {
    LocalRun run = binding.run();
    String answer = null;
    String failure = null;
    boolean paused = false;
    run.approvals().acquire(() -> context.verifyControl().cancellationRequested());
    try {
      TaskBlockerCode blocker = recoveryBlocker(context.initialFrame(), run.lease(), settlement);
      if (blocker != null) {
        failure =
            switch (blocker) {
              case EXECUTION_STOPPED -> DesktopFailure.CANCELLED;
              case EXTERNAL_OUTCOME_UNKNOWN -> DesktopFailure.UNCERTAIN;
              default -> Conversation.INTERRUPTED;
            };
      } else {
        run.assertActive(run.lease());
        if (Conversation.AWAITING.equals(run.turn().status())
            && run.getCommandMode() != verifyGrant.apply(run.turn().input())) {
          throw new DesktopFailure(DesktopFailure.UNAVAILABLE);
        }
        EngineRunResult result =
            engine.execute(
                binding,
                journal.current(),
                context,
                delegation.tool(run),
                delegation.completion(run.turn()));
        switch (result) {
          case EngineRunResult.Completed(String text, _) when text != null && !text.isBlank() ->
              answer = text;
          case EngineRunResult.PausedForDecision _ ->
              paused = Conversation.AWAITING.equals(run.turn().status());
          case EngineRunResult.OutcomeUnknown _ -> failure = DesktopFailure.UNCERTAIN;
          default -> failure = DesktopFailure.MODEL;
        }
      }
    } catch (DurableException failureInRuntime) {
      throw failureInRuntime;
    } catch (RuntimeException | LinkageError error) {
      failure = DesktopFailure.modelError(error);
    } finally {
      run.approvals().release();
    }
    if (!closed) {
      if (context.verifyControl().cancellationRequested()) {
        run.cancel();
      }
      if (!paused || !run.keepRunning()) {
        run.finish(
            answer, answer == null && failure == null ? "internal_error" : failure, () -> {});
      }
    }
  }

  @Override
  public void close() {
    closed = true;
    bindings.values().forEach(task -> task.run().detach());
    runtime.close();
    backend.close();
    bindings.clear();
  }
}
