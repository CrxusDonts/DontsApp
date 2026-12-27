package com.donts.backend.agent.infrastructure.engine.durable;

import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableJson;
import io.agentscope.durable.DurableRuntime;
import io.agentscope.durable.DurableTypes.ThreadBinding;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.HarnessAdapter;
import io.agentscope.durable.HarnessContext;
import io.agentscope.durable.SessionBackend;
import java.util.List;
import java.util.Optional;
import lombok.AccessLevel;
import lombok.RequiredArgsConstructor;

/**
 * 用户消息和后台接续都由同一个 Durable 主线程解码、恢复和结算。宿主只在已取得执行权后绑定资源。
 *
 * @param <I> 只含业务标识的主线程输入
 */
@RequiredArgsConstructor(access = AccessLevel.PROTECTED)
public abstract class MainTurnHarness<I extends DurableTurns.Command> implements HarnessAdapter {
  /** 主线程和子任务使用同一个后端。 */
  private final SessionBackend backend;

  /** 显式绑定本执行端的框架定义和状态版本。 */
  private final ThreadBinding definition;

  /** 只允许宿主注册的输入类型。 */
  private final Class<I> type;

  /** 宿主只需选择并发、租约和错误处理策略。 */
  public final DurableRuntime.Builder runtimeBuilder(List<DurableRuntime.HarnessModule> modules) {
    DurableRuntime.Builder builder =
        DurableRuntime.builder()
            .backend(backend)
            .harness(definition.harness(), definition.definitionVersion(), this)
            .allowCompletionWakeups(true);
    modules.forEach(builder::harness);
    return builder;
  }

  @Override
  public final Capabilities capabilities() {
    return new Capabilities(
        definition.stateVersion(),
        RecoveryBoundary.CHECKPOINT,
        EventDelivery.DELTA,
        false,
        List.of("text"));
  }

  @Override
  public final void execute(HarnessContext context) {
    dispatch(context, null);
  }

  @Override
  public final void settle(HarnessContext context, TurnStatus status, String error) {
    dispatch(context, status);
  }

  private void dispatch(HarnessContext context, TurnStatus settlement) {
    try {
      I input = DurableJson.convert(context.initialFrame().input(), type);
      MainTurn turn = new MainTurn(backend, context, settlement);
      Optional<MainTurn.Result> result = invoke(turn, input);
      if (result.isPresent()) {
        TurnStatus status = turn.finish(result.get());
        committed(input, status);
      }
    } catch (DurableException failure) {
      throw failure;
    } catch (RuntimeException failure) {
      // Durable 持久化异常信息。仅保留分类，禁止把 SQL、凭据或工具参数带进恢复记录。
      throw new DurableException(
          DurableException.Code.UNAVAILABLE, failure.getClass().getSimpleName(), failure);
    }
  }

  /** 仅宿主主动关闭、需由下次启动接管时返回空，保留当前检查点。 */
  protected abstract Optional<MainTurn.Result> invoke(MainTurn turn, I input);

  /** 框架提交成功后才能发布审批或接收后续任务。 */
  protected void committed(I input, TurnStatus status) {}
}
