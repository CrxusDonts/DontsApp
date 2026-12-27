package com.donts.backend.agent.infrastructure.engine.durable;

import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.model.TaskBlockerCode;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.infrastructure.engine.checkpoint.DurableCheckpoint;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableTypes.Commit;
import io.agentscope.durable.DurableTypes.Frame;
import io.agentscope.durable.DurableTypes.Lease;
import io.agentscope.durable.DurableTypes.LeaseControl;
import io.agentscope.durable.DurableTypes.RunChange;
import io.agentscope.durable.DurableTypes.RunStatus;
import io.agentscope.durable.DurableTypes.Signal;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.DurableTypes.WaitCondition;
import io.agentscope.durable.HarnessContext;
import io.agentscope.durable.SessionBackend;
import java.util.List;
import lombok.AccessLevel;
import lombok.RequiredArgsConstructor;

/**
 * 一次 Durable 执行权。只在主线程适配器的本次回调内使用，宿主不能单独确认框架回合。
 * 业务可以在同一任务下多次唤醒，检查点和执行记录始终绑定当前操作和租约。
 */
@RequiredArgsConstructor(access = AccessLevel.PACKAGE)
public final class MainTurn {
  /**
   * 宿主写入业务回执后重新读取的结果。
   *
   * @param status 当前操作的业务状态
   * @param blocker 业务阻断码，不含工具输入
   * @param deadlineMillis 审批的绝对截止时间。零表示业务另行管理截止时间
   */
  public record Result(TaskStatus status, String blocker, long deadlineMillis) {}

  /** 当前主线程所属的会话库。 */
  private final SessionBackend backend;

  /** 由框架签发，包含本次进入时的检查点和受保护的提交入口。 */
  private final HarnessContext context;

  /** 接管未完成的收尾时以框架终态为准。 */
  private final TurnStatus settlement;

  /** 仅外部需要持久化 Run 投影时登记，以便收尾时一并确认。 */
  private boolean started;

  public Lease lease() {
    return context.lease();
  }

  public String plannedRunId() {
    return context.plannedRunId();
  }

  /** 高频心跳读取框架的控制快照。 */
  public LeaseControl control() {
    return context.control();
  }

  /** 交付和副作用边界必须直接核实租约。 */
  public LeaseControl verifyControl() {
    return context.verifyControl();
  }

  public boolean settling() {
    return settlement != null;
  }

  private boolean stopping(TaskStatus status) {
    return status == TaskStatus.STOPPING || settlement == TurnStatus.CANCELLED;
  }

  /** 没有外部回执的副作用不可重放。框架指定收尾后不得再次调用模型。 */
  public TaskBlockerCode recoveryBlocker(RunLease lease, TaskStatus status) {
    if (DurableCheckpoint.hasUnconfirmedAction(context.initialFrame(), lease)) {
      return TaskBlockerCode.EXTERNAL_OUTCOME_UNKNOWN;
    }
    if (stopping(status)) {
      return TaskBlockerCode.EXECUTION_STOPPED;
    }
    return settling() ? TaskBlockerCode.EXECUTION_INTERRUPTED : null;
  }

  public DurableCheckpoint checkpoint(RunLease lease, String wakeFrom) {
    return new DurableCheckpoint(backend, context, lease, wakeFrom);
  }

  /** 将业务侧绑定的稳定编号记录到框架，后续检查点沿用这次执行权。 */
  public void startRun() {
    if (settling() || started) {
      throw new IllegalStateException("Cannot start another run in this turn");
    }
    RunChange start = new RunChange(plannedRunId(), RunStatus.RUNNING, null, null, true);
    context.commit(
        new Commit(
            "start:" + plannedRunId(),
            context.commitRevision(),
            context.initialFrame().checkpoint(),
            List.of(),
            List.of(),
            List.of(),
            List.of(),
            TurnStatus.RUNNING,
            null,
            null,
            null,
            null,
            start,
            List.of()));
    started = true;
  }

  TurnStatus finish(Result result) {
    TurnStatus projected = turnStatus(result.status());
    // 业务围栏拒绝了迟到的写入时，强制收尾也不能跨过仍在执行或待审批的回合。
    if (settling() && !projected.terminal()) {
      throw new DurableException(DurableException.Code.UNAVAILABLE, "Task settlement not recorded");
    }
    TurnStatus status = settling() ? settlement : projected;
    Frame frame = context.frame();
    // 挂起时只能确认本轮开始前已看到的决断，保留提交期间刚收到的唤醒信号。
    Frame observed = status.terminal() ? frame : context.initialFrame();
    List<String> consumed =
        observed.signals().stream()
            .filter(signal -> DurableTurns.DECISION.equals(signal.key()))
            .map(Signal::id)
            .toList();
    WaitCondition wait =
        status == TurnStatus.WAITING
            ? new WaitCondition(DurableTurns.DECISION, result.deadlineMillis())
            : null;
    RunChange run =
        started
            ? new RunChange(
                plannedRunId(), runStatus(status), result.status().getCode(), result.blocker())
            : null;
    context.commit(
        new Commit(
            "end:" + plannedRunId(),
            frame.turn().revision(),
            frame.checkpoint(),
            List.of(),
            List.of(),
            consumed,
            List.of(),
            status,
            wait,
            status == TurnStatus.SUCCEEDED ? DurableCheckpoint.completed(frame) : null,
            status == TurnStatus.FAILED ? result.blocker() : null,
            null,
            run,
            List.of()));
    return status;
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
