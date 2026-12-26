package com.donts.backend.desktop;

import com.donts.backend.agent.infrastructure.engine.checkpoint.DurableCheckpoint;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Result;
import com.donts.backend.desktop.Conversation.Turn;
import com.donts.backend.desktop.DesktopEngine.Binding;
import com.donts.backend.desktop.mcp.DesktopMcp;
import com.donts.backend.desktop.workspace.WorkspaceTools.CommandMode;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableJson;
import io.agentscope.durable.DurableRuntime;
import io.agentscope.durable.DurableTypes.Commit;
import io.agentscope.durable.DurableTypes.Frame;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.HarnessAdapter;
import io.agentscope.durable.HarnessContext;
import io.agentscope.durable.SessionBackend;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.Consumer;
import lombok.Getter;

/** 每个已授权会话只有一个框架执行宿主，原主线程串行接受用户消息和后台完成通知。 */
final class DesktopSession implements HarnessAdapter {
  /** 执行定义与检查点版本。 */
  private static final String NAME = "donts-local";

  /** 由账户私有目录持有的会话投影。 */
  @Getter private final DesktopJournal journal;

  /** 各任务分别消费首次受理时绑定的模型与权限，不在命令或检查点保存凭据。 */
  private final Map<String, Binding> bindings = new ConcurrentHashMap<>();

  /** 本机 Durable 存储，内置 SQLite 的生命周期与运行时一致。 */
  private final SessionBackend backend;

  /** 唯一主线程，委派工作由同一运行时的异步分工线程接管。 */
  private final ThreadKey main;

  /** 两端共享的 Agent 行为和本机权限。 */
  private final DesktopEngine engine;

  /** 当前会话的后台工作入口。 */
  @Getter private final DesktopDelegation delegation;

  /** 框架负责领取、心跳、检查点、唤醒和中断恢复。 */
  private final DurableRuntime runtime;

  /** 主动关闭时保留可安全续跑的任务。 */
  private volatile boolean closed;

  /** 仅包含已授权的业务标识。
   * @param taskId 原任务
   * @param childId 已完成的分工，正常主回合为空
   * @param wakeId 完成通知去重标识，用户输入为空
   */
  private record Command(String taskId, String childId, String wakeId) {}

  DesktopSession(
      DesktopStore files,
      Conversation before,
      DesktopEngine engine,
      Consumer<Map<String, Object>> output) {
    this.engine = engine;
    journal = new DesktopJournal(files, output, before);
    main = new ThreadKey(new SessionKey("desktop", before.id()), "main");
    backend = DesktopState.open(files.directory(), before.id());
    delegation = new DesktopDelegation(backend, journal, bindings, this::wake);
    try {
      runtime =
          DurableRuntime.builder()
              .backend(backend)
              .harness(NAME, "1", this)
              .harness(delegation.getJobs())
              .allowCompletionWakeups(true)
              .parallelism(5)
              .leaseDuration(Duration.ofSeconds(5))
              .pollInterval(Duration.ofMillis(200))
              .onError(
                  (key, failure) ->
                      System.getLogger(DesktopSession.class.getName())
                          .log(
                              System.Logger.Level.WARNING,
                              "Desktop runtime: " + failure.getClass().getSimpleName()))
              .build();
      runtime.createSession(main.session(), NAME);
    } catch (RuntimeException error) {
      backend.close();
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
  }

  boolean busy() {
    return journal.current().turns().stream().anyMatch(Turn::live);
  }

  Optional<Turn> unbound() {
    return journal.current().turns().stream()
        .filter(Turn::live)
        .filter(t -> !bindings.containsKey(t.taskId()))
        .findFirst();
  }

  LocalRun current() {
    if (journal.current().turns().isEmpty()) {
      return null;
    }
    Turn last = journal.current().last();
    Binding binding = bindings.get(last.taskId());
    return binding != null && last.active() ? binding.run() : null;
  }

  synchronized void send(
      Conversation.Input input,
      String key,
      CommandMode mode,
      DesktopMemory memory,
      DesktopMcp mcp,
      Consumer<String> accepted) {
    Conversation admitted = journal.admit(input);
    Turn turn = admitted.last();
    LocalRun run = new LocalRun(journal, turn, mode);
    try {
      bindings.put(turn.taskId(), engine.bind(run, admitted, key, memory, mcp));
      submit(turn);
      accepted.accept(turn.taskId());
      runtime.start();
    } catch (RuntimeException failure) {
      run.finish(null, DesktopFailure.modelError(failure), () -> bindings.remove(turn.taskId()));
      throw failure;
    }
  }

  synchronized Map<String, ?> resume(
      String provider, String model, String key, CommandMode mode, DesktopMemory memory) {
    Conversation conversation = journal.current();
    List<Turn> live = conversation.turns().stream().filter(Turn::live).toList();
    boolean matched = false;
    for (Turn turn : live) {
      if (!turn.input().provider().equals(provider) || !turn.input().model().equals(model)) {
        continue;
      }
      matched = true;
      bindings.computeIfAbsent(
          turn.taskId(),
          id ->
              engine.bind(
                  new LocalRun(journal, turn, turn.active() ? mode : CommandMode.NONE),
                  conversation,
                  key,
                  memory,
                  null));
    }
    if (!matched) {
      throw new DesktopFailure(DesktopFailure.AUTH);
    }
    if (unbound().isPresent()) {
      return target(unbound().orElseThrow());
    }
    for (Turn turn : live) {
      if (turn.active()) {
        submit(turn);
      }
    }
    runtime.start();
    return Map.of("taskIds", live.stream().map(Turn::taskId).toList());
  }

  static Map<String, Object> target(Turn turn) {
    return Map.of(
        "resumable", true, "provider", turn.input().provider(), "model", turn.input().model());
  }

  private void submit(Turn turn) {
    backend.submit(main, turn.taskId(), DurableJson.value(new Command(turn.taskId(), null, null)));
  }

  private synchronized void wake(Result result) {
    if (!closed) {
      backend.submit(
          main,
          result.wakeId(),
          DurableJson.value(
              new Command(result.job().task().taskId(), result.job().childId(), result.wakeId())));
    }
  }

  void cancel() {
    Turn current = journal.current().last();
    if (!current.active()) {
      return;
    }
    Binding binding = bindings.get(current.taskId());
    if (binding != null) {
      binding.run().cancel();
    }
    backend
        .admission(main, current.taskId())
        .ifPresent(receipt -> backend.cancel(main, receipt.turnId(), "cancel:" + current.taskId()));
    if (binding == null || unbound().isPresent()) {
      journal.save(current.finish(DesktopFailure.CANCELLED, DesktopFailure.CANCELLED));
    }
  }

  @Override
  public Capabilities capabilities() {
    return new Capabilities(
        "1", RecoveryBoundary.CHECKPOINT, EventDelivery.DELTA, false, List.of("text"));
  }

  @Override
  public void execute(HarnessContext context) {
    invoke(context, null);
  }

  @Override
  public void settle(HarnessContext context, TurnStatus status, String error) {
    invoke(context, status);
  }

  private void invoke(HarnessContext context, TurnStatus settlement) {
    Command cmd = DurableJson.convert(context.initialFrame().input(), Command.class);
    Binding binding;
    synchronized (this) {
      binding = bindings.get(cmd.taskId());
    }
    if (closed) {
      return;
    }
    Turn turn = journal.current().turn(cmd.taskId());
    if (cmd.wakeId() != null) {
      if (binding != null && settlement == null) {
        delegation.deliver(cmd.taskId(), cmd.childId(), cmd.wakeId(), engine);
      }
    } else if (turn.active()) {
      if (binding == null) {
        throw new DurableException(
            DurableException.Code.UNAVAILABLE, "Missing desktop authorization");
      }
      executeMain(context, binding, settlement);
    }
    if (closed) {
      return;
    }
    Turn current = journal.current().turn(cmd.taskId());
    TurnStatus status =
        settlement != null
            ? settlement
            : cmd.wakeId() != null || Conversation.COMPLETED.equals(current.status())
                ? TurnStatus.SUCCEEDED
                : DesktopFailure.CANCELLED.equals(current.status())
                    ? TurnStatus.CANCELLED
                    : TurnStatus.FAILED;
    Frame frame = context.frame();
    context.commit(
        new Commit(
            "finish:" + context.plannedRunId(),
            frame.turn().revision(),
            frame.checkpoint(),
            List.of(),
            List.of(),
            List.of(),
            List.of(),
            status,
            null,
            null,
            null));
    if (!current.live()) {
      bindings.remove(cmd.taskId());
    }
  }

  private void executeMain(HarnessContext context, Binding binding, TurnStatus settlement) {
    LocalRun run = binding.run();
    String answer = null;
    String failure = null;
    try {
      if (settlement != null) {
        failure =
            settlement == TurnStatus.CANCELLED
                ? DesktopFailure.CANCELLED
                : Conversation.INTERRUPTED;
      } else if (DurableCheckpoint.hasUnconfirmedAction(context.initialFrame(), run.lease())) {
        failure = DesktopFailure.UNCERTAIN;
      } else {
        run.assertActive(run.lease());
        run.setVerifyApproval(context::verifyControl);
        answer = engine.execute(binding, journal.current(), context, delegation.tool(run));
      }
    } catch (RuntimeException | LinkageError error) {
      failure = DesktopFailure.modelError(error);
    } finally {
      if (!closed) {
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
