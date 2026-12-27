package com.donts.backend.agent.infrastructure.engine.durable.cloud;

import com.donts.backend.agent.application.task.cloud.TaskCoordinator;
import com.donts.backend.agent.application.task.cloud.dto.TaskRunBinding;
import com.donts.backend.agent.application.task.cloud.port.TaskStore;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.cloud.model.AgentTask;
import com.donts.backend.agent.domain.task.model.TaskBlockerCode;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.infrastructure.engine.durable.MainTurn;
import com.donts.backend.agent.infrastructure.engine.durable.MainTurnHarness;
import com.donts.backend.agent.infrastructure.execution.task.AgentWorker;
import com.donts.backend.agent.infrastructure.persistence.task.TaskMapper;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableTypes.Lease;
import io.agentscope.durable.DurableTypes.LeaseControl;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.SessionBackend;
import java.time.Instant;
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

  public CloudTaskAdapter(
      TaskCoordinator coordinator,
      TaskStore tasks,
      TaskMapper projection,
      AgentWorker worker,
      SessionBackend backend) {
    super(backend, CloudTaskHandoff.BINDING, CloudTaskInput.class);
    this.coordinator = coordinator;
    this.tasks = tasks;
    this.projection = projection;
    this.worker = worker;
  }

  @Override
  protected Optional<MainTurn.Result> invoke(MainTurn turn, CloudTaskInput input) {
    Lease claim = turn.lease();
    String owner = claim.session().namespace();
    AgentTask task = tasks.loadAggregate(owner, input.taskId());
    if (!claim.session().sessionId().equals(task.conversationId())) {
      throw new DurableException(DurableException.Code.INVALID, "Task session mismatch");
    }
    if (!stale(task, input) && !(turn.settling() && task.status() == TaskStatus.COMPLETED)) {
      Optional<RunLease> bound = bind(turn, task, input);
      if (bound.isPresent()) {
        RunLease lease = bound.get();
        task = tasks.loadAggregate(owner, input.taskId());
        TaskBlockerCode blocker = blocked(task, turn, lease);
        if (blocker != null) {
          coordinator.finish(lease, null, blocker.getCode());
        } else {
          turn.startRun();
          executeRun(turn, lease, input);
        }
        task = tasks.loadAggregate(owner, input.taskId());
      }
    }
    TaskStatus status = stale(task, input) ? TaskStatus.CANCELLED : task.status();
    return Optional.of(new MainTurn.Result(status, task.blocker(), 0));
  }

  private static boolean stale(AgentTask task, CloudTaskInput input) {
    return task.budgetEpoch() != input.budgetEpoch() || task.supersededByTaskId() != null;
  }

  private Optional<RunLease> bind(MainTurn turn, AgentTask task, CloudTaskInput input) {
    Lease claim = turn.lease();
    // 业务表沿用 UUID，完整的框架 Run 标识由同一 claim 确定，重复收尾能定位同一次运行。
    String run = turn.plannedRunId().substring("run_".length());
    if (turn.settling() && run.equals(task.currentRunId())) {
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
            .settling(turn.settling())
            .budgetEpoch(task.budgetEpoch())
            .runId(run)
            .expiresAt(Instant.ofEpochMilli(claim.expiresAt()))
            .build();
    return coordinator.bindRun(binding);
  }

  private static TaskBlockerCode blocked(AgentTask task, MainTurn turn, RunLease lease) {
    if (TaskBlockerCode.requiresVerification(
        task.blocker(), task.hasInFlightExternalAction(), task.hasUnknownDelivery())) {
      return TaskBlockerCode.EXTERNAL_OUTCOME_UNKNOWN;
    }
    TaskBlockerCode blocker = turn.recoveryBlocker(lease, task.status());
    if (blocker != null) {
      return blocker;
    }
    return task.hasPendingProposals() ? TaskBlockerCode.APPROVAL_REQUIRED : null;
  }

  private void executeRun(MainTurn turn, RunLease lease, CloudTaskInput input) {
    AtomicLong deadline = new AtomicLong(turn.lease().expiresAt());
    Runnable verify = () -> project(turn, lease, deadline, true);
    verify.run();
    String wakeFrom = input.goalRevision() == lease.goalRevision() ? input.wakeFrom() : null;
    CloudCheckpoint.run(
        current -> turn.checkpoint(current, wakeFrom),
        () -> worker.execute(lease, () -> project(turn, lease, deadline, false), verify));
  }

  private void project(MainTurn turn, RunLease lease, AtomicLong deadline, boolean verify) {
    try {
      LeaseControl control = verify ? turn.verifyControl() : turn.control();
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
