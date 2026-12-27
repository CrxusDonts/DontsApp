package com.donts.backend.agent.infrastructure.engine.durable;

import io.agentscope.durable.DurableJson;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.SessionSpec;
import io.agentscope.durable.DurableTypes.Signal;
import io.agentscope.durable.DurableTypes.ThreadBinding;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.DurableTypes.TurnReceipt;
import io.agentscope.durable.SessionBackend;
import java.util.Optional;
import lombok.AccessLevel;
import lombok.RequiredArgsConstructor;

/** 两端共用的主线程准入。用户消息和后台唤醒使用同一 FIFO，重启按原业务号核对。 */
@RequiredArgsConstructor(access = AccessLevel.PRIVATE)
public final class DurableTurns {
  /** 宿主提交的审批决定或外部回执，唤醒正在等待的主回合。 */
  static final String DECISION = "x.donts.decision";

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

  /** 只提醒原回合重读审批账本，信号不表达同意。返回 false 表示回合已关闭。 */
  public boolean notifyDecision(TurnReceipt receipt, String id, long revision) {
    if (!main.equals(receipt.thread())) {
      throw new IllegalArgumentException("Unexpected decision target");
    }
    if (backend.turn(main, receipt.turnId()).status().terminal()) {
      return false;
    }
    backend.signal(main, receipt.turnId(), new Signal(id, DECISION, DurableJson.value(revision)));
    return true;
  }

  public void cancel(String requestId) {
    admission(requestId)
        .filter(receipt -> !backend.turn(main, receipt.turnId()).status().terminal())
        .ifPresent(receipt -> backend.cancel(main, receipt.turnId(), "stop:" + requestId));
  }
}
