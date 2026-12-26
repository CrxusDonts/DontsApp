package com.donts.backend.agent.infrastructure.engine.durable;

import com.donts.backend.agent.application.conversation.dto.ConversationMessageCommand;
import com.donts.backend.agent.application.conversation.dto.ConversationMessageKind;
import com.donts.backend.agent.application.conversation.dto.ConversationMessageRole;
import com.donts.backend.agent.application.conversation.port.ConversationStore;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.agent.application.task.port.TaskStore;
import com.donts.backend.agent.domain.task.model.AgentTask;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.infrastructure.engine.delegation.BackgroundReportModel;
import com.donts.backend.agent.infrastructure.engine.superagent.BackgroundSummary;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Result;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Task;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationMapper;
import com.donts.backend.identity.api.ExecutionIdentity;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.HarnessContext;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.UUID;
import lombok.RequiredArgsConstructor;
import org.apache.commons.lang3.StringUtils;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionTemplate;

/** 后台回合完成后由主线程串行汇报。提交与发信各用一次幂等键，崩溃后无需另建收件队列。 */
@Component
@RequiredArgsConstructor
public class BackgroundCompletionDelivery {
  /** 每个后台回合只唤醒一次。 */
  private static final String SUCCEEDED = "succeeded";

  /** 汇报用的只读主模型受原授权与预算约束。 */
  private final BackgroundReportModel models;

  /** 主回合和后台汇报从同一入口按会话交接。 */
  private final CloudTaskHandoff handoff;

  /** 读取原任务目标和授权。 */
  private final TaskStore tasks;

  /** 原会话的消息与事件同事务追加。 */
  private final ConversationStore conversations;

  /** 助手答复没有用户操作标识，重试时用消息本身的稳定标识查重。 */
  private final ConversationMapper messages;

  /** 发送前复核用户会话。 */
  private final ExecutionIdentity identity;

  /** 模型调用放在事务外，持锁后重读业务状态再发送。 */
  private final TransactionTemplate transactions;

  public void wake(Result result) {
    if (!SUCCEEDED.equals(result.status()) || StringUtils.isBlank(result.summary())) {
      return;
    }
    Task source = result.job().task();
    transactions.executeWithoutResult(
        transaction -> {
          tasks.lockConversation(source.ownerId(), source.conversationId());
          AgentTask task = tasks.loadAggregate(source.ownerId(), source.taskId());
          if (current(source, task)) {
            SessionKey session = new SessionKey(source.ownerId(), source.conversationId());
            CloudTaskInput input =
                new CloudTaskInput(task.id(), task.budgetEpoch(), task.goalRevision(), result);
            handoff.report(session, input);
          }
        });
  }

  void deliver(HarnessContext context, CloudTaskInput input) {
    Result result = input.report();
    Task source = result.job().task();
    SessionKey session = context.lease().session();
    if (!source.ownerId().equals(session.namespace())
        || !source.conversationId().equals(session.sessionId())
        || !source.taskId().equals(input.taskId())
        || !SUCCEEDED.equals(result.status())) {
      throw new DurableException(DurableException.Code.INVALID, "Report session mismatch");
    }
    String id =
        UUID.nameUUIDFromBytes((session + "/" + result.wakeId()).getBytes(StandardCharsets.UTF_8))
            .toString();
    if (messages.findMessageById(source.ownerId(), source.conversationId(), id) != null) {
      return;
    }
    AgentTask parent = tasks.loadAggregate(source.ownerId(), source.taskId());
    if (!admitted(input, parent)) {
      return;
    }
    verify(context);
    String assignment =
        tasks.findView(source.ownerId(), source.taskId()).stream()
            .flatMap(view -> view.delegatedTasks().stream())
            .filter(child -> child.id().equals(result.job().childId()))
            .map(DelegatedTaskView::goal)
            .findFirst()
            .orElse(null);
    String text =
        BackgroundSummary.generate(
            models.openReportModel(result),
            parent.goal(),
            parent.answer(),
            assignment,
            result,
            Duration.ofSeconds(90));
    verify(context);
    transactions.executeWithoutResult(
        transaction -> {
          tasks.lockConversation(source.ownerId(), source.conversationId());
          AgentTask current = tasks.loadAggregate(source.ownerId(), source.taskId());
          if (admitted(input, current)
              && messages.findMessageById(source.ownerId(), source.conversationId(), id) == null) {
            ConversationMessageCommand message =
                ConversationMessageCommand.builder()
                    .id(id)
                    .ownerId(source.ownerId())
                    .conversationId(source.conversationId())
                    .role(ConversationMessageRole.ASSISTANT)
                    .kind(ConversationMessageKind.STATUS_REPLY)
                    .content(text)
                    .build();
            conversations.appendMessage(message);
          }
        });
  }

  private static void verify(HarnessContext context) {
    if (context.verifyControl().cancellationRequested()) {
      throw new DurableException(DurableException.Code.FENCED, "Report cancelled");
    }
  }

  private boolean admitted(CloudTaskInput input, AgentTask task) {
    return current(input.report().job().task(), task)
        && task.budgetEpoch() == input.budgetEpoch()
        && task.goalRevision() == input.goalRevision()
        && task.status() == TaskStatus.COMPLETED
        && identity.isActive(new SessionReference(task.ownerId(), task.sessionDigest()));
  }

  private static boolean current(Task source, AgentTask task) {
    return source.ownerId().equals(task.ownerId())
        && source.conversationId().equals(task.conversationId())
        && source.taskId().equals(task.id())
        && task.supersededByTaskId() == null
        && task.status() != TaskStatus.CANCELLED
        && task.status() != TaskStatus.STOPPING;
  }
}
