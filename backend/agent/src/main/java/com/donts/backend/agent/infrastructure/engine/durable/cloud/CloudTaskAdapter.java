package com.donts.backend.agent.infrastructure.engine.durable.cloud;

import com.donts.backend.agent.application.task.cloud.TaskCoordinator;
import com.donts.backend.agent.application.task.cloud.dto.TaskRunBinding;
import com.donts.backend.agent.application.task.cloud.port.TaskStore;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.cloud.model.AgentTask;
import com.donts.backend.agent.domain.task.model.TaskBlockerCode;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.infrastructure.engine.checkpoint.DurableCheckpoint;
import com.donts.backend.agent.infrastructure.engine.durable.DurableTurns;
import com.donts.backend.agent.infrastructure.engine.durable.MainTurnHarness;
import com.donts.backend.agent.infrastructure.execution.task.AgentWorker;
import com.donts.backend.agent.infrastructure.persistence.task.TaskMapper;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableTypes.Commit;
import io.agentscope.durable.DurableTypes.Frame;
import io.agentscope.durable.DurableTypes.Lease;
import io.agentscope.durable.DurableTypes.LeaseControl;
import io.agentscope.durable.DurableTypes.RunChange;
import io.agentscope.durable.DurableTypes.RunStatus;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.HarnessContext;
import io.agentscope.durable.SessionBackend;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicLong;
import org.springframework.stereotype.Component;

/** 主回合的框架适配器。只有 Durable 签发的执行权能绑定任务并发起推理。 */
@Component
public class CloudTaskAdapter extends MainTurnHarness<CloudTaskInput> {
  /** 任务执行权绑定、工作集冻结及业务收尾。 */
  private final TaskCoordinator coordinator;

  /** 用于区分上次已提交的业务结果和可继续执行的回合。 */
  private final TaskStore tasks;

  /** 现有业务写入围栏只接受框架签发的绝对有效期。 */
  private final TaskMapper projection;

  /** 一次受控执行。 */
  private final AgentWorker worker;

  /** 从当前会话的主线程读取已结算回合，恢复分工前的原生上下文。 */
  private final SessionBackend backend;

  public CloudTaskAdapter(
      TaskCoordinator coordinator,
      TaskStore tasks,
      TaskMapper projection,
      AgentWorker worker,
      SessionBackend backend) {
    super(CloudTaskHandoff.BINDING, CloudTaskInput.class);
    this.coordinator = coordinator;
    this.tasks = tasks;
    this.projection = projection;
    this.worker = worker;
    this.backend = backend;
  }

  @Override
  protected void invoke(HarnessContext context, CloudTaskInput input, TurnStatus settlement) {
    Frame frame = context.initialFrame();
    Lease claim = context.lease();
    String owner = claim.session().namespace();
    AgentTask task = tasks.loadAggregate(owner, input.taskId());
    if (!claim.session().sessionId().equals(task.conversationId())) {
      throw new DurableException(DurableException.Code.INVALID, "Task session mismatch");
    }
    boolean started = false;
    if (task.budgetEpoch() == input.budgetEpoch()
        && task.supersededByTaskId() == null
        && !(settlement != null && task.status() == TaskStatus.COMPLETED)) {
      Optional<RunLease> bound = bind(context, task, input, settlement);
      if (bound.isPresent()) {
        RunLease lease = bound.get();
        task = tasks.loadAggregate(owner, input.taskId());
        TaskBlockerCode blocker = blocked(task, settlement, frame, lease);
        if (blocker != null) {
          coordinator.finish(lease, null, blocker.getCode());
        } else {
          startRun(context, frame);
          started = true;
          executeRun(context, lease, input);
        }
        task = tasks.loadAggregate(owner, input.taskId());
      }
    }
    boolean stale = task.budgetEpoch() != input.budgetEpoch() || task.supersededByTaskId() != null;
    DurableTurns.finish(
        context,
        settlement,
        stale ? TaskStatus.CANCELLED : task.status(),
        task.blocker(),
        started,
        0);
  }

  private Optional<RunLease> bind(
      HarnessContext context, AgentTask task, CloudTaskInput input, TurnStatus settlement) {
    Lease claim = context.lease();
    // 业务表沿用 UUID，完整的框架 Run 标识由同一 claim 确定，重复收尾能定位同一次运行。
    String run = context.plannedRunId().substring("run_".length());
    if (settlement != null && run.equals(task.currentRunId())) {
      RunLease existing =
          RunLease.builder()
              .runId(run)
              .taskId(task.id())
              .ownerId(task.ownerId())
              .conversationId(task.conversationId())
              .sessionDigest(task.sessionDigest())
              .fencing(task.fence())
              .goalRevision(task.goalRevision())
              .build();
      return Optional.of(existing);
    }
    TaskRunBinding binding =
        TaskRunBinding.builder()
            .ownerId(task.ownerId())
            .conversationId(task.conversationId())
            .taskId(task.id())
            .wakeId(input.wakeId())
            .wakeGoalRevision(input.goalRevision())
            .epoch(claim.epoch())
            .budgetEpoch(task.budgetEpoch())
            .runId(run)
            .expiresAt(Instant.ofEpochMilli(claim.expiresAt()))
            .build();
    return coordinator.bindRun(binding);
  }

  private static TaskBlockerCode blocked(
      AgentTask task, TurnStatus settlement, Frame frame, RunLease lease) {
    boolean stopping = task.status() == TaskStatus.STOPPING || settlement == TurnStatus.CANCELLED;
    if (!stopping && task.hasPendingProposals()) {
      return TaskBlockerCode.APPROVAL_REQUIRED;
    }
    if (TaskBlockerCode.requiresVerification(
        task.blocker(), task.hasInFlightExternalAction(), task.hasUnknownDelivery())) {
      return TaskBlockerCode.EXTERNAL_OUTCOME_UNKNOWN;
    }
    return recoveryBlocker(frame, lease, stopping ? TurnStatus.CANCELLED : settlement);
  }

  private static void startRun(HarnessContext context, Frame frame) {
    RunChange start = new RunChange(context.plannedRunId(), RunStatus.RUNNING, null, null, true);
    context.commit(
        new Commit(
            "start:" + context.plannedRunId(),
            context.commitRevision(),
            frame.checkpoint(),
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
  }

  private void executeRun(HarnessContext context, RunLease lease, CloudTaskInput input) {
    AtomicLong deadline = new AtomicLong(context.lease().expiresAt());
    Runnable verify = () -> project(context, lease, deadline, true);
    verify.run();
    String wakeFrom = input.goalRevision() == lease.goalRevision() ? input.wakeFrom() : null;
    CloudCheckpoint.run(
        current -> new DurableCheckpoint(backend, context, current, wakeFrom),
        () -> worker.execute(lease, () -> project(context, lease, deadline, false), verify));
  }

  private void project(
      HarnessContext context, RunLease lease, AtomicLong deadline, boolean verify) {
    try {
      LeaseControl control = verify ? context.verifyControl() : context.control();
      if (control.cancellationRequested() || control.status() == TurnStatus.PAUSING) {
        throw new DurableException(DurableException.Code.FENCED, "Invocation stopped");
      }
      if (control.expiresAt() > deadline.get()) {
        projection.projectDeadline(lease.runId(), Instant.ofEpochMilli(control.expiresAt()));
        deadline.accumulateAndGet(control.expiresAt(), Math::max);
      }
    } catch (DurableException error) {
      if (!verify && error.code() == DurableException.Code.FENCED) {
        throw new BusinessException(ErrorCode.AGENT_LEASE_LOST);
      }
      throw error;
    }
  }
}
