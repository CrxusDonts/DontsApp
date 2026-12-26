package com.donts.backend.agent.infrastructure.engine.delegation;

import com.donts.backend.agent.application.model.port.TaskModelRequestPort;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelFactory;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Job;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Result;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Task;
import com.donts.backend.agent.infrastructure.execution.task.AgentModelGate;
import com.donts.backend.agent.infrastructure.persistence.task.BackgroundJobMapper;
import com.donts.backend.agent.infrastructure.persistence.task.BackgroundJobRow;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.ExecutionIdentity;
import io.agentscope.core.model.Model;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 分工模型和主会话汇报模型共用原任务的真实请求绑定、原子计量、准入及设备权限。 */
@Component
@RequiredArgsConstructor
public class BackgroundReportModel {
  /** 原任务、分工与框架 Job 的唯一关联。 */
  private final BackgroundJobMapper bindings;

  /** 发起任务的设备会话。 */
  private final ExecutionIdentity identity;

  /** 会话当前模型及预算结算入口。 */
  private final TaskModelRequestPort selections;

  /** 每个请求独立解析已绑定模型。 */
  private final AgentModelFactory factory;

  /** 与所有主模型共用并发门禁。 */
  private final AgentModelGate gate;

  /** 模型请求和用量追踪。 */
  private final AgentTracer tracer;

  /** 只允许为已成功的原分工领取无工具主汇报模型。 */
  public Model openReportModel(Result result) {
    return open(require(result.job(), true).lease(true));
  }

  BackgroundJobRow lookup(Job job) {
    Task task = job.task();
    BackgroundJobRow row = bindings.owned(task.ownerId(), task.taskId(), job.childId());
    if (row == null
        || !row.conversationId().equals(task.conversationId())
        || row.jobId() != null && !row.jobId().equals(job.jobId())) {
      return null;
    }
    return row;
  }

  boolean authorized(Job job, boolean reporting) {
    BackgroundJobRow row = lookup(job);
    return row != null && row.authorized(identity, reporting);
  }

  BackgroundJobRow require(Job job, boolean reporting) {
    BackgroundJobRow row = lookup(job);
    if (row == null || !row.authorized(identity, reporting)) {
      throw new BusinessException(ErrorCode.AGENT_LEASE_LOST);
    }
    return row;
  }

  Model open(RunLease lease) {
    SelectedTaskModel model = new SelectedTaskModel(selections, factory, lease, true);
    model.setModelGate(gate);
    model.setTracer(tracer);
    model.setTransientRetryBackoffs(List.of());
    model.setKeepRunning(
        () -> {
          BackgroundJobRow row = bindings.owned(lease.ownerId(), lease.taskId(), lease.childId());
          return row != null && row.authorized(identity, lease.reporting());
        });
    return model;
  }

  boolean vision(RunLease lease) {
    return selections.supportsVision(lease);
  }
}
