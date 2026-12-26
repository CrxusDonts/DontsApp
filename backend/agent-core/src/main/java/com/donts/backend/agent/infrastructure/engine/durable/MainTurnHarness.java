package com.donts.backend.agent.infrastructure.engine.durable;

import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.model.TaskBlockerCode;
import com.donts.backend.agent.infrastructure.engine.checkpoint.DurableCheckpoint;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableJson;
import io.agentscope.durable.DurableTypes.Frame;
import io.agentscope.durable.DurableTypes.ThreadBinding;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.HarnessAdapter;
import io.agentscope.durable.HarnessContext;
import java.util.List;
import lombok.AccessLevel;
import lombok.RequiredArgsConstructor;

/**
 * 用户消息和后台接续都由同一个 Durable 主线程解码、恢复和结算。宿主只在已取得执行权后绑定资源。
 *
 * @param <I> 只含业务标识的主线程输入
 */
@RequiredArgsConstructor(access = AccessLevel.PROTECTED)
public abstract class MainTurnHarness<I extends DurableTurns.Command> implements HarnessAdapter {
  /** 显式绑定本执行端的框架定义和状态版本。 */
  private final ThreadBinding definition;

  /** 只允许宿主注册的输入类型。 */
  private final Class<I> type;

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
      invoke(context, input, settlement);
    } catch (DurableException failure) {
      throw failure;
    } catch (RuntimeException failure) {
      // Durable 持久化异常信息。仅保留分类，禁止把 SQL、凭据或工具参数带进恢复记录。
      throw new DurableException(
          DurableException.Code.UNAVAILABLE, failure.getClass().getSimpleName(), failure);
    }
  }

  protected abstract void invoke(HarnessContext context, I input, TurnStatus settlement);

  /** 缺少外部执行回执时不得再次执行工具。框架要求收尾时不能重新进入模型循环。 */
  protected static TaskBlockerCode recoveryBlocker(
      Frame frame, RunLease lease, TurnStatus settlement) {
    if (DurableCheckpoint.hasUnconfirmedAction(frame, lease)) {
      return TaskBlockerCode.EXTERNAL_OUTCOME_UNKNOWN;
    }
    if (settlement == TurnStatus.CANCELLED) {
      return TaskBlockerCode.EXECUTION_STOPPED;
    }
    return settlement == null ? null : TaskBlockerCode.EXECUTION_INTERRUPTED;
  }
}
