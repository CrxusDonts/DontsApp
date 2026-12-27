package com.donts.backend.agent.infrastructure.engine.delegation.cloud;

import com.donts.backend.agent.application.model.port.TaskModelRequestPort;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelGate;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.model.provider.AgentModelFactory;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Job;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Task;
import com.donts.backend.agent.infrastructure.persistence.task.BackgroundJobMapper;
import com.donts.backend.agent.infrastructure.persistence.task.BackgroundJobRow;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.ExecutionIdentity;
import io.agentscope.core.model.Model;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 分工模型使用原任务的模型绑定、原子计量、准入及设备权限。 */
@Component
@RequiredArgsConstructor
final class BackgroundWorkerModels {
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

  boolean authorized(Job job) {
    BackgroundJobRow row = lookup(job);
    return row != null && row.active(identity);
  }

  BackgroundJobRow require(Job job) {
    BackgroundJobRow row = lookup(job);
    if (row == null || !row.active(identity)) {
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
          return row != null && row.active(identity);
        });
    return model;
  }

  boolean vision(RunLease lease) {
    return selections.supportsVision(lease);
  }
}
