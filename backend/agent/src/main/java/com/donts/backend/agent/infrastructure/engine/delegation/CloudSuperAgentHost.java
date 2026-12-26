package com.donts.backend.agent.infrastructure.engine.delegation;

import com.donts.backend.agent.application.capability.port.CapabilityStore;
import com.donts.backend.agent.application.material.ExecutionResults;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.DelegatedTaskOutcome;
import com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining;
import com.donts.backend.agent.application.task.dto.ExecutionPolicySnapshot;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.policy.port.ExecutionPolicyAccess;
import com.donts.backend.agent.application.task.port.DelegatedTaskStore;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.domain.task.model.DelegatedErrorCode;
import com.donts.backend.agent.infrastructure.engine.durable.BackgroundCompletionDelivery;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.agent.infrastructure.engine.observability.BackgroundTraceContext;
import com.donts.backend.agent.infrastructure.engine.observability.TraceRequest;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost;
import com.donts.backend.agent.infrastructure.persistence.task.BackgroundJobMapper;
import com.donts.backend.agent.infrastructure.persistence.task.BackgroundJobRow;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import io.agentscope.core.model.Model;
import io.agentscope.core.tool.AgentTool;
import io.opentelemetry.api.trace.Span;
import io.opentelemetry.context.Context;
import java.time.Clock;
import java.time.Instant;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 云端只读分工的业务边界。每次执行或恢复均从原任务重新核验授权和预算。 */
@Component
@RequiredArgsConstructor
final class CloudSuperAgentHost implements SuperAgentHost {
  /** 尚在执行的业务分工。 */
  private static final String RUNNING = "running";

  /** 已成功且可唤醒主回合。 */
  private static final String SUCCEEDED = "succeeded";

  /** 分工的持久化身份。 */
  private final BackgroundJobMapper bindings;

  /** 分工的增量轨迹及终态写入。 */
  private final DelegatedTaskStore tasks;

  /** 任务准入时冻结且只能收紧的工具范围。 */
  private final CapabilityStore capabilities;

  /** 每次执行复用官方模型绑定和业务预算。 */
  private final BackgroundReportModel models;

  /** 原任务执行策略。 */
  private final ExecutionPolicyAccess policies;

  /** 原任务当前剩余额度。 */
  private final TaskBudgetStore budgets;

  /** 受限、计量的知识查询工具。 */
  private final CloudDelegatedReadTools reads;

  /** 超长最终正文的不可变回执。 */
  private final ExecutionResults results;

  /** 通过原会话的主线程提交完成事件。 */
  private final BackgroundCompletionDelivery delivery;

  /** 异步模型调用的关联跟踪。 */
  private final AgentTracer tracer;

  /** 计算当前可用的活跃执行时间。 */
  private final Clock clock;

  @Override
  public void authorize(Task task) {
    if (!bindings.owns(task.ownerId(), task.conversationId(), task.taskId())) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
  }

  @Override
  public void accepted(Job job) {
    Task task = job.task();
    if (bindings.accept(
            task.ownerId(), task.conversationId(), task.taskId(), job.childId(), job.jobId())
        != 1) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
  }

  @Override
  public boolean active(Job job) {
    return models.authorized(job, false);
  }

  @Override
  public Worker open(Job job, String turnId) {
    BackgroundJobRow row = models.require(job, false);
    RunLease lease = row.lease(false);
    CapabilitySnapshot snapshot =
        capabilities
            .find(lease.ownerId(), lease.taskId())
            .orElseThrow(() -> new BusinessException(ErrorCode.AGENT_SCOPE_REQUIRED));
    if (!snapshot.toolNames().contains(AgentToolNames.DELEGATE_TASKS)) {
      throw new BusinessException(ErrorCode.AGENT_SCOPE_REQUIRED);
    }
    Set<String> allowed = new HashSet<>(DelegatedScope.KNOWLEDGE.getAllowedTools());
    allowed.retainAll(snapshot.toolNames());
    allowed.removeAll(snapshot.askToolNames());
    Instant deadline = deadline(row, lease);
    Model model = models.open(lease);
    List<AgentTool> tools =
        reads.build(lease, deadline, () -> active(job), () -> models.vision(lease));
    Span span = startTrace(row, turnId);
    return Worker.builder()
        .model(model)
        .scope(DelegatedScope.KNOWLEDGE)
        .allowedTools(allowed)
        .tools(tools)
        .deadline(deadline)
        .trace(tracer.isolatedReactorContext(Context.root().with(span)))
        .release(span::end)
        .build();
  }

  private Instant deadline(BackgroundJobRow row, RunLease lease) {
    ExecutionPolicySnapshot snapshot =
        policies
            .find(row.ownerId(), row.taskId(), row.budgetEpoch())
            .orElseThrow(() -> new BusinessException(ErrorCode.AGENT_LEASE_LOST));
    ExecutionBudgetRemaining remaining = budgets.remaining(lease);
    if (remaining.activeMillis() <= 0 || remaining.modelRequests() <= 1) {
      throw new BusinessException(ErrorCode.AGENT_BUDGET_EXHAUSTED);
    }
    long seconds = Math.clamp(snapshot.initialOptions().requestTimeoutSeconds() * 2L, 300L, 600L);
    Instant absolute = row.startedAt().plusSeconds(seconds);
    Instant available = clock.instant().plusMillis(remaining.activeMillis());
    return absolute.isBefore(available) ? absolute : available;
  }

  private Span startTrace(BackgroundJobRow row, String turnId) {
    Context parent = BackgroundTraceContext.restore(row.traceParent());
    TraceRequest request =
        TraceRequest.builder()
            .spanName("delegate_tasks.reader")
            .observationType("agent")
            .sessionId(row.conversationId())
            .userId(row.ownerId())
            .metadata(Map.of("taskId", row.taskId(), "childId", row.childId(), "turnId", turnId))
            .build();
    return tracer.startSpan(request, parent);
  }

  @Override
  public void progress(Job job, String turnId, int iteration) {
    RunLease lease = models.require(job, false).lease(false);
    tasks.recordIteration(lease, job.childId(), iteration, "正在分析");
  }

  @Override
  public void completed(Result result) {
    completed(result, result.summary());
  }

  @Override
  public void completed(Result result, String fullText) {
    Job job = result.job();
    BackgroundJobRow row = models.lookup(job);
    if (row == null || !RUNNING.equals(row.status())) {
      return;
    }
    RunLease lease = row.lease(false);
    boolean active = active(job);
    String status = active ? result.status() : "cancelled";
    DelegatedTaskOutcome.DelegatedTaskOutcomeBuilder outcome =
        DelegatedTaskOutcome.builder().status(status);
    if (SUCCEEDED.equals(status)) {
      outcome.summary(result.summary()).truncated(result.truncated());
      if (result.truncated()) {
        String ref = results.store(lease, job.childId(), fullText);
        outcome.fullResultRef(ref).fullResultChars(fullText.codePointCount(0, fullText.length()));
      }
    } else {
      DelegatedErrorCode error =
          "cancelled".equals(status)
              ? DelegatedErrorCode.PARENT_CANCELLED
              : DelegatedErrorCode.MODEL_ERROR;
      outcome.errorCode(error.getCode()).errorMessage(error.getDesc());
    }
    try {
      tasks.finish(lease, job.childId(), outcome.build());
    } catch (BusinessException race) {
      BackgroundJobRow latest = models.lookup(job);
      if (latest != null && RUNNING.equals(latest.status())) {
        throw race;
      }
    }
  }

  @Override
  public void wake(Result result) {
    if (SUCCEEDED.equals(result.status()) && models.authorized(result.job(), true)) {
      delivery.wake(result);
    }
  }
}
