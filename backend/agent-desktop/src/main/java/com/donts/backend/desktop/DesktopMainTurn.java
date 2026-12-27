package com.donts.backend.desktop;

import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.domain.task.model.TaskBlockerCode;
import com.donts.backend.agent.infrastructure.engine.checkpoint.DurableCheckpoint;
import com.donts.backend.agent.infrastructure.engine.durable.DurableTurns;
import com.donts.backend.agent.infrastructure.engine.durable.MainTurn;
import com.donts.backend.agent.infrastructure.engine.durable.MainTurnHarness;
import com.donts.backend.desktop.DesktopEngine.Binding;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableRuntime;
import io.agentscope.durable.DurableTypes.ThreadBinding;
import io.agentscope.durable.SessionBackend;
import java.time.Duration;
import java.util.List;
import java.util.Optional;

/** 将已获准的本机回合接入共享运行时。推理和工具执行期间不占用会话准入锁。 */
final class DesktopMainTurn extends MainTurnHarness<DesktopMainTurn.Command> {
  /** 执行定义和检查点版本。 */
  static final ThreadBinding DEFINITION = new ThreadBinding("donts-local", "1", "1");

  /**
   * @param taskId 原业务任务
   * @param operationId 对应用户输入或一次整批唤醒的稳定受理号
   * @param wakeFrom 发起分工的上一轮操作号，用户输入为空
   */
  record Command(String taskId, String operationId, String wakeFrom)
      implements DurableTurns.Command {}

  /** 负责准入、授权和回执发布的会话。 */
  private final DesktopSession session;

  /** 已绑定本机工具的共享模型循环。 */
  private final DesktopEngine engine;

  /** 对应操作的项目授权。 */
  private final DesktopTaskBindings bindings;

  /** 共享当前会话内已注册的后台工具与 Job。 */
  private final DesktopDelegation delegation;

  DesktopMainTurn(
      SessionBackend backend,
      DesktopSession session,
      DesktopEngine engine,
      DesktopTaskBindings bindings,
      DesktopDelegation delegation) {
    super(backend, DEFINITION, Command.class);
    this.session = session;
    this.engine = engine;
    this.bindings = bindings;
    this.delegation = delegation;
  }

  DurableRuntime runtime() {
    return runtimeBuilder(List.of(delegation.getJobs()))
        .parallelism(5)
        .leaseDuration(Duration.ofSeconds(5))
        .pollInterval(Duration.ofMillis(200))
        .onError(
            (key, error) ->
                System.getLogger(DesktopMainTurn.class.getName())
                    .log(
                        System.Logger.Level.WARNING,
                        "Desktop runtime failure: "
                            + (error instanceof DurableException failure
                                ? failure.code().name()
                                : error.getClass().getSimpleName())))
        .build();
  }

  @Override
  protected Optional<MainTurn.Result> invoke(MainTurn execution, Command cmd) {
    Binding binding = session.prepare(cmd, execution);
    if (binding != null && !session.isClosed()) {
      executeMain(execution, binding);
    }
    return session.settle(cmd);
  }

  @Override
  protected void awaitingDecision(Command cmd) {
    session.publishApproval(cmd);
  }

  private void executeMain(MainTurn execution, Binding binding) {
    LocalRun run = binding.run();
    String answer = null;
    String failure = null;
    boolean paused = false;
    run.approvals().acquire(() -> execution.verifyControl().cancellationRequested());
    try {
      TaskBlockerCode blocker = execution.recoveryBlocker(run.lease(), run.turn().taskStatus());
      if (blocker != null) {
        failure =
            switch (blocker) {
              case EXECUTION_STOPPED -> DesktopFailure.CANCELLED;
              case EXTERNAL_OUTCOME_UNKNOWN -> DesktopFailure.UNCERTAIN;
              default -> Conversation.INTERRUPTED;
            };
      } else {
        run.assertActive(run.lease());
        if (Conversation.AWAITING.equals(run.turn().status())) {
          bindings.verify(run);
        }
        DurableCheckpoint state = execution.checkpoint(run.lease(), run.turn().wakeFrom());
        EngineRunResult result =
            engine.execute(binding, state, delegation.tool(run), delegation.completion(run.turn()));
        switch (result) {
          case EngineRunResult.Completed(String text, _) when text != null && !text.isBlank() ->
              answer = text;
          case EngineRunResult.PausedForDecision _ ->
              paused = Conversation.AWAITING.equals(run.turn().status());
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
    if (!session.isClosed()) {
      if (execution.verifyControl().cancellationRequested()) {
        run.cancel();
      }
      if (!paused || !run.keepRunning()) {
        run.finish(
            answer, answer == null && failure == null ? "internal_error" : failure, () -> {});
      }
    }
  }
}
