package com.donts.backend.agent.infrastructure.engine.durable;

import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.infrastructure.engine.checkpoint.DurableCheckpoint;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableJson;
import io.agentscope.durable.DurableTypes.Commit;
import io.agentscope.durable.DurableTypes.Frame;
import io.agentscope.durable.DurableTypes.RunChange;
import io.agentscope.durable.DurableTypes.RunStatus;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.SessionSpec;
import io.agentscope.durable.DurableTypes.Signal;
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
  /** 宿主提交的审批决定或外部回执，唤醒正在等待的主回合。 */
  private static final String DECISION = "x.donts.decision";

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

  /**
   * 只在业务回执落盘后确认本回合。重启时框架指定的收尾优先，不从半写入的业务状态推断成功。
   *
   * @param context 当前执行权及检查点
   * @param settlement 框架强制收尾，正常执行时为空
   * @param task 宿主核对当前操作号和目标后读取的业务状态
   * @param blocker 业务阻断码，不含工具输入
   * @param started 当前执行权是否显式登记了 Run
   * @param deadlineMillis 审批的绝对截止时间。零表示业务另行管理截止时间
   */
  public static void finish(
      HarnessContext context,
      TurnStatus settlement,
      TaskStatus task,
      String blocker,
      boolean started,
      long deadlineMillis) {
    TurnStatus status = settlement != null ? settlement : turnStatus(task);
    Frame frame = context.frame();
    // 挂起时只能确认本轮开始前已看到的决断，保留提交期间刚收到的唤醒信号。
    Frame observed = status.terminal() ? frame : context.initialFrame();
    List<String> consumed =
        observed.signals().stream()
            .filter(signal -> DECISION.equals(signal.key()))
            .map(Signal::id)
            .toList();
    WaitCondition wait =
        status == TurnStatus.WAITING ? new WaitCondition(DECISION, deadlineMillis) : null;
    RunChange run =
        started
            ? new RunChange(context.plannedRunId(), runStatus(status), task.getCode(), blocker)
            : null;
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
            status == TurnStatus.SUCCEEDED ? DurableCheckpoint.completed(frame) : null,
            status == TurnStatus.FAILED ? blocker : null,
            null,
            run,
            List.of()));
  }

  private static TurnStatus turnStatus(TaskStatus task) {
    return switch (task) {
      case COMPLETED -> TurnStatus.SUCCEEDED;
      case BLOCKED -> TurnStatus.FAILED;
      case CANCELLED -> TurnStatus.CANCELLED;
      case WAITING_CONFIRMATION -> TurnStatus.WAITING;
      case QUEUED -> TurnStatus.RUNNING;
      case RUNNING, STOPPING ->
          throw new DurableException(
              DurableException.Code.UNAVAILABLE, "Run settlement incomplete");
    };
  }

  private static RunStatus runStatus(TurnStatus status) {
    return switch (status) {
      case SUCCEEDED -> RunStatus.COMPLETED;
      case FAILED -> RunStatus.FAILED;
      default -> RunStatus.STOPPED;
    };
  }
}
