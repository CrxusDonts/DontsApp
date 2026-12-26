package com.donts.backend.agent.infrastructure.engine.durable;

import com.donts.backend.agent.application.task.TaskCoordinator;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.dto.TaskRunBinding;
import com.donts.backend.agent.application.task.port.TaskStore;
import com.donts.backend.agent.domain.task.model.AgentTask;
import com.donts.backend.agent.domain.task.model.TaskBlockerCode;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.infrastructure.engine.checkpoint.DurableCheckpoint;
import com.donts.backend.agent.infrastructure.execution.task.AgentWorker;
import com.donts.backend.agent.infrastructure.persistence.task.TaskMapper;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableJson;
import io.agentscope.durable.DurableTypes.Commit;
import io.agentscope.durable.DurableTypes.Frame;
import io.agentscope.durable.DurableTypes.Lease;
import io.agentscope.durable.DurableTypes.LeaseControl;
import io.agentscope.durable.DurableTypes.RunChange;
import io.agentscope.durable.DurableTypes.RunStatus;
import io.agentscope.durable.DurableTypes.Signal;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.DurableTypes.WaitCondition;
import io.agentscope.durable.HarnessAdapter;
import io.agentscope.durable.HarnessContext;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicLong;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 主回合的框架适配器。只有 Durable 签发的执行权能绑定任务并发起推理。 */
@Component
@RequiredArgsConstructor
public class CloudTaskAdapter implements HarnessAdapter {
  /** 任务执行权绑定、工作集冻结及业务收尾。 */
  private final TaskCoordinator coordinator;

  /** 用于区分上次已提交的业务结果和可继续执行的回合。 */
  private final TaskStore tasks;

  /** 现有业务写入围栏只接受框架签发的绝对有效期。 */
  private final TaskMapper projection;

  /** 后台完成回执也由同一主线程串行处理。 */
  private final BackgroundCompletionDelivery reports;

  /** 一次受控执行。 */
  private final AgentWorker worker;

  @Override
  public Capabilities capabilities() {
    return new Capabilities(
        CloudTaskHandoff.BINDING.stateVersion(),
        RecoveryBoundary.CHECKPOINT,
        EventDelivery.DELTA,
        false,
        List.of("text"));
  }

  @Override
  public void execute(HarnessContext context) {
    try {
      invoke(context, null);
    } catch (DurableException failure) {
      throw failure;
    } catch (RuntimeException failure) {
      // Durable 将错误消息写入恢复记录。只传递稳定分类，不持久化 SQL、模型请求或工具参数。
      throw new DurableException(
          DurableException.Code.UNAVAILABLE, failure.getClass().getSimpleName(), failure);
    }
  }

  @Override
  public void settle(HarnessContext context, TurnStatus status, String error) {
    invoke(context, status);
  }

  private void invoke(HarnessContext context, TurnStatus settlement) {
    Frame frame = context.initialFrame();
    CloudTaskInput input = DurableJson.convert(frame.input(), CloudTaskInput.class);
    if (input.report() != null) {
      if (settlement == null) {
        reports.deliver(context, input);
      }
      Frame latest = context.frame();
      context.commit(
          new Commit(
              "report:" + context.plannedRunId(),
              latest.turn().revision(),
              latest.checkpoint(),
              List.of(),
              List.of(),
              List.of(),
              List.of(),
              settlement == null ? TurnStatus.SUCCEEDED : settlement,
              null,
              null,
              null));
      return;
    }
    Lease claim = context.lease();
    String owner = claim.session().namespace();
    AgentTask task = tasks.loadAggregate(owner, input.taskId());
    if (!claim.session().sessionId().equals(task.conversationId())) {
      throw new DurableException(DurableException.Code.INVALID, "Task session mismatch");
    }
    boolean started = false;
    if (task.budgetEpoch() == input.budgetEpoch() && task.supersededByTaskId() == null) {
      Optional<RunLease> bound = bind(context, task, settlement);
      if (bound.isPresent()) {
        RunLease lease = bound.get();
        task = tasks.loadAggregate(owner, input.taskId());
        TaskBlockerCode blocker = blocked(task, settlement, frame, lease);
        if (blocker != null) {
          coordinator.finish(lease, null, blocker.getCode());
        } else {
          startRun(context, frame);
          started = true;
          executeRun(context, lease);
        }
        task = tasks.loadAggregate(owner, input.taskId());
      }
    }
    complete(context, task, input, started, settlement);
  }

  private Optional<RunLease> bind(HarnessContext context, AgentTask task, TurnStatus settlement) {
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
            .epoch(claim.epoch())
            .budgetEpoch(task.budgetEpoch())
            .runId(run)
            .expiresAt(Instant.ofEpochMilli(claim.expiresAt()))
            .build();
    return coordinator.bindRun(binding);
  }

  private static TaskBlockerCode blocked(
      AgentTask task, TurnStatus settlement, Frame frame, RunLease lease) {
    if (task.status() == TaskStatus.STOPPING || settlement == TurnStatus.CANCELLED) {
      return TaskBlockerCode.EXECUTION_STOPPED;
    }
    if (task.hasPendingProposals()) {
      return TaskBlockerCode.APPROVAL_REQUIRED;
    }
    if (task.hasUnknownDelivery()
        || task.hasInFlightExternalAction()
        || DurableCheckpoint.hasUnconfirmedAction(frame, lease)) {
      return TaskBlockerCode.EXTERNAL_OUTCOME_UNKNOWN;
    }
    return settlement == null ? null : TaskBlockerCode.EXECUTION_INTERRUPTED;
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

  private void executeRun(HarnessContext context, RunLease lease) {
    AtomicLong deadline = new AtomicLong(context.lease().expiresAt());
    Runnable verify = () -> project(context, lease, deadline, true);
    verify.run();
    CloudCheckpoint.run(
        context,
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

  private static void complete(
      HarnessContext context,
      AgentTask task,
      CloudTaskInput input,
      boolean started,
      TurnStatus settlement) {
    TurnStatus status = settlement != null ? settlement : status(task, input);
    Frame latest = context.frame();
    // 仅消费已在本轮开头看到的决断。待批事务后刚抵达的信号应保留给下一轮恢复。
    List<Signal> observed = status.terminal() ? latest.signals() : context.initialFrame().signals();
    List<String> consumed =
        observed.stream()
            .filter(signal -> CloudTaskHandoff.DECISION.equals(signal.key()))
            .map(Signal::id)
            .toList();
    WaitCondition waiting =
        status == TurnStatus.WAITING ? new WaitCondition(CloudTaskHandoff.DECISION, 0) : null;
    RunStatus outcome =
        switch (status) {
          case SUCCEEDED -> RunStatus.COMPLETED;
          case FAILED -> RunStatus.FAILED;
          default -> RunStatus.STOPPED;
        };
    RunChange finished =
        started
            ? new RunChange(
                context.plannedRunId(), outcome, task.status().getCode(), task.blocker())
            : null;
    context.commit(
        new Commit(
            "end:" + context.plannedRunId(),
            latest.turn().revision(),
            latest.checkpoint(),
            List.of(),
            List.of(),
            consumed,
            List.of(),
            status,
            waiting,
            null,
            status == TurnStatus.FAILED ? task.blocker() : null,
            null,
            finished,
            List.of()));
  }

  private static TurnStatus status(AgentTask task, CloudTaskInput input) {
    if (task.budgetEpoch() != input.budgetEpoch() || task.supersededByTaskId() != null) {
      return TurnStatus.CANCELLED;
    }
    return switch (task.status()) {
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
}
