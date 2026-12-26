package com.donts.backend.agent.infrastructure.engine.durable;

import io.agentscope.durable.DurableJson;
import io.agentscope.durable.DurableTypes.Commit;
import io.agentscope.durable.DurableTypes.Frame;
import io.agentscope.durable.DurableTypes.RunChange;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.SessionSpec;
import io.agentscope.durable.DurableTypes.ThreadBinding;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.DurableTypes.TurnReceipt;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.DurableTypes.WaitCondition;
import io.agentscope.durable.HarnessContext;
import io.agentscope.durable.SessionBackend;
import java.util.List;
import java.util.Optional;
import lombok.AccessLevel;
import lombok.RequiredArgsConstructor;

/** 两端共用的主线程准入。用户消息和后台唤醒使用同一 FIFO，重启按原业务号核对。 */
@RequiredArgsConstructor(access = AccessLevel.PRIVATE)
public final class DurableTurns {
  /** 业务任务可有多个回合，原请求及其重投必须使用同一个受理号。 */
  public interface Command {
    String taskId();

    String operationId();
  }

  /** 由本机账户或云端服务持有的执行数据库。 */
  private final SessionBackend backend;

  /** 归属于固定执行端的唯一主线程。 */
  private final ThreadKey main;

  public static DurableTurns open(
      SessionBackend backend, SessionKey session, ThreadBinding binding) {
    backend.create(new SessionSpec(session, binding, null));
    return new DurableTurns(backend, new ThreadKey(session, "main"));
  }

  public ThreadKey thread() {
    return main;
  }

  public Optional<TurnReceipt> admission(String requestId) {
    return backend.admission(main, requestId);
  }

  /** 重投仍然使用框架自身的输入冲突检查，不能仅凭业务号复用不同内容的回执。 */
  public TurnReceipt submit(Command input) {
    return backend.submit(main, input.operationId(), DurableJson.value(input));
  }

  public void cancel(String requestId) {
    admission(requestId)
        .filter(receipt -> !backend.turn(main, receipt.turnId()).status().terminal())
        .ifPresent(receipt -> backend.cancel(main, receipt.turnId(), "stop:" + requestId));
  }

  /** 每次提交保留最新检查点，Durable 校验本次执行权与版本并决定下一步调度。 */
  public static void finish(
      HarnessContext context,
      TurnStatus status,
      WaitCondition wait,
      String error,
      RunChange run,
      List<String> consumed) {
    Frame frame = context.frame();
    context.commit(
        new Commit(
            "end:" + context.plannedRunId(),
            frame.turn().revision(),
            frame.checkpoint(),
            List.of(),
            List.of(),
            consumed,
            List.of(),
            status,
            wait,
            null,
            error,
            null,
            run,
            List.of()));
  }
}
