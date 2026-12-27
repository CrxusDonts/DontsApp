package com.donts.backend.agent.infrastructure.engine.durable.cloud;

import com.donts.backend.agent.application.task.cloud.port.TaskStore;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Result;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Task;
import com.donts.backend.agent.infrastructure.persistence.task.BackgroundJobMapper;
import com.donts.backend.agent.infrastructure.persistence.task.BackgroundJobRow;
import com.donts.backend.agent.infrastructure.persistence.task.TaskWake;
import com.donts.backend.identity.api.ExecutionIdentity;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import io.agentscope.durable.DurableTypes.SessionKey;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

/** 框架通知只触发原主循环。用于调用工具的证据、授权和预算全部从原业务任务重读。 */
@Component
@RequiredArgsConstructor
public class BackgroundCompletionDelivery {
  /** 确保更早受理的用户消息先交给同一主线程。 */
  private final CloudTaskHandoff handoff;

  /** 串行化同会话的分工完成和新用户消息。 */
  private final TaskStore tasks;

  /** 原分工的任务、目标和设备归属。 */
  private final BackgroundJobMapper jobs;

  /** 尚未由主循环消费的整组分工。 */
  private final TaskWake wakeups;

  /** 首次交接前先检查原设备。 */
  private final ExecutionIdentity identity;

  @Transactional
  public void wake(Result result) {
    Task source = result.job().task();
    tasks.lockConversation(source.ownerId(), source.conversationId());
    BackgroundJobRow row = jobs.owned(source.ownerId(), source.taskId(), result.job().childId());
    if (row == null
        || !row.eligible()
        || !source.conversationId().equals(row.conversationId())
        || !result.job().jobId().equals(row.jobId())
        || !identity.isActive(new SessionReference(row.ownerId(), row.sessionDigest()))) {
      return;
    }
    String key = wakeups.ready(row.ownerId(), row.taskId());
    if (key != null) {
      SessionKey session = new SessionKey(row.ownerId(), row.conversationId());
      String predecessor =
          row.parentWakeId() == null
              ? new CloudTaskInput(row.taskId(), row.budgetEpoch()).operationId()
              : row.parentWakeId();
      CloudTaskInput input =
          new CloudTaskInput(row.taskId(), row.budgetEpoch(), row.goalRevision(), key, predecessor);
      handoff.wake(session, input);
    }
  }
}
