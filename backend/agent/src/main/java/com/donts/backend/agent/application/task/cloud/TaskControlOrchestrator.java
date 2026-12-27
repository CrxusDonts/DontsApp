package com.donts.backend.agent.application.task.cloud;

import com.donts.backend.agent.application.capability.cloud.port.CapabilityStore;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationMessageAction;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationMessageCommand;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationMessageKind;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationMessageRole;
import com.donts.backend.agent.application.conversation.cloud.port.ConversationContextUsageResolver;
import com.donts.backend.agent.application.conversation.cloud.port.ConversationStore;
import com.donts.backend.agent.application.conversation.dto.ConversationContextUsage;
import com.donts.backend.agent.application.conversation.dto.DocumentDraftRequest;
import com.donts.backend.agent.application.model.cloud.port.SessionModelAdmission;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelView;
import com.donts.backend.agent.application.task.cloud.dto.PreparedControlAction;
import com.donts.backend.agent.application.task.cloud.dto.PreparedQueueAction;
import com.donts.backend.agent.application.task.cloud.dto.QueueAction;
import com.donts.backend.agent.application.task.cloud.dto.TaskQueueWakeRequestedEvent;
import com.donts.backend.agent.application.task.cloud.dto.TaskTransitionCommit;
import com.donts.backend.agent.application.task.cloud.dto.TaskView;
import com.donts.backend.agent.application.task.cloud.policy.port.ExecutionPolicyAccess;
import com.donts.backend.agent.application.task.cloud.port.TaskStore;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.domain.task.cloud.model.AgentTask;
import com.donts.backend.agent.domain.task.cloud.model.TaskActionKind;
import com.donts.backend.agent.domain.task.cloud.model.TaskTransition;
import com.donts.backend.agent.domain.task.model.DeliveryRequirement;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

/**
 * 任务控制动作（steer/edit/resume/queueAction/cancel/restrictToReadOnly）及跨存储预算/交付协调编排器。
 */
@Component
@RequiredArgsConstructor
public class TaskControlOrchestrator {
  /** 任务纯持久化端口。 */
  private final TaskStore tasks;

  /** 同事务追加补充动作关联的会话消息。 */
  private final ConversationStore conversations;

  /** 任务能力快照读取与只读收紧端口。 */
  private final CapabilityStore capabilityStore;

  /** 预算周期执行策略存储端口。 */
  private final ExecutionPolicyAccess executionPolicies;

  /** 会话模型选择准入与修订校验端口。 */
  private final SessionModelAdmission modelSelections;

  /** 可选注入的实时会话上下文占用解析端口。 */
  private final ObjectProvider<ConversationContextUsageResolver> contextUsageResolver;

  /** 提交后发布队列唤醒事件的应用事件发布器。 */
  private final ApplicationEventPublisher eventPublisher;

  public Optional<TaskView> findView(String ownerId, String taskId) {
    return tasks.findView(ownerId, taskId);
  }

  public List<TaskView> listViews(String ownerId, String conversationId) {
    return tasks.listViews(ownerId, conversationId);
  }

  @Transactional
  public void restrictToReadOnly(String ownerId, String taskId, long goalRevision) {
    capabilityStore.restrictToReadOnly(ownerId, taskId, goalRevision);
  }

  @Transactional
  public TaskView steer(
      SessionReference session,
      String taskId,
      String operationId,
      long expectedRevision,
      String instruction) {
    return executeControlAction(
        session, taskId, operationId, expectedRevision, TaskActionKind.STEER, instruction);
  }

  @Transactional
  public TaskView editQueued(
      SessionReference session,
      String taskId,
      String operationId,
      long expectedRevision,
      String newGoal) {
    return executeControlAction(
        session, taskId, operationId, expectedRevision, TaskActionKind.EDIT, newGoal);
  }

  @Transactional
  public TaskView resume(
      SessionReference session, String taskId, String operationId, long expectedRevision) {
    return executeControlAction(
        session, taskId, operationId, expectedRevision, TaskActionKind.RESUME, null);
  }

  @Transactional
  public TaskView queueAction(SessionReference session, String taskId, QueueAction action) {
    PreparedQueueAction prepared = tasks.prepareQueueAction(session, taskId, action);
    if (prepared.replayView() != null) {
      return prepared.replayView();
    }
    AgentTask aggregate = prepared.aggregate();
    TaskView result = applyTransition(aggregate, aggregate.cancel());
    if (action.appliesToRunningTask()) {
      String steerOperation = UUID.randomUUID().toString();
      executeControlAction(
          session,
          action.targetTaskId(),
          steerOperation,
          action.targetGoalRevision(),
          TaskActionKind.STEER,
          prepared.sourceGoal());
      ConversationMessageCommand message =
          ConversationMessageCommand.builder()
              .conversationId(prepared.conversationId())
              .ownerId(session.ownerId())
              .operationId(steerOperation)
              .role(ConversationMessageRole.USER)
              .kind(ConversationMessageKind.USER_INPUT)
              .content(prepared.sourceGoal())
              .action(ConversationMessageAction.STEER)
              .targetTaskId(action.targetTaskId())
              .targetGoalRevision(action.targetGoalRevision())
              .linkedTaskId(action.targetTaskId())
              .build();
      conversations.appendMessage(message);
    }
    tasks.recordQueueAction(
        taskId,
        action.operationId(),
        prepared.actionKind(),
        action.goalRevision(),
        action.targetTaskId(),
        action.targetGoalRevision());
    return result;
  }

  @Transactional
  public TaskView cancel(String ownerId, String taskId) {
    AgentTask aggregate = tasks.lockForCancel(ownerId, taskId);
    return applyTransition(aggregate, aggregate.cancel());
  }

  @Transactional
  public TaskView applyTransition(AgentTask previous, TaskTransition transition) {
    AgentTask next = transition.next();
    List<DeliveryRequirement> nextRevisionRequirements = List.of();
    if (next.goalRevision() > previous.goalRevision()) {
      CapabilitySnapshot snapshot = capabilityStore.find(next.ownerId(), next.id()).orElseThrow();
      nextRevisionRequirements =
          snapshot.documentDraft() == null
              ? snapshot.executionInputs().requirements(next.id(), next.goalRevision())
              : DocumentDraftRequest.deliveries(snapshot.documentDraft(), next.goalRevision());
    }
    TaskTransitionCommit commit =
        tasks.commitTransition(previous, transition, nextRevisionRequirements);
    TaskView view = commit.view();
    ConversationContextUsage contextUsage =
        commit.terminal()
            ? TerminalContextUsageSupport.resolve(
                tasks, contextUsageResolver, previous.ownerId(), previous.conversationId(), view)
            : null;
    tasks.appendTaskTransitionEvent(
        previous.ownerId(), previous.id(), view, commit.intent(), commit.blocker(), contextUsage);
    if (eventPublisher != null
        && (commit.requeue() || commit.terminal() || next.status() == TaskStatus.STOPPING)) {
      eventPublisher.publishEvent(new TaskQueueWakeRequestedEvent());
    }
    return view;
  }

  private TaskView executeControlAction(
      SessionReference session,
      String taskId,
      String operationId,
      long expectedRevision,
      TaskActionKind kind,
      String instruction) {
    PreparedControlAction prepared =
        tasks.prepareControlAction(
            session, taskId, operationId, expectedRevision, kind, instruction);
    if (prepared.replayView() != null) {
      return prepared.replayView();
    }
    TaskTransition transition = prepared.transition();
    if (transition.openNewBudgetEpoch()) {
      ModelView binding =
          modelSelections.existingBindingForSession(session, prepared.conversationId());
      ModelExecutionOptions initialOptions =
          modelSelections.initialOptions(session.ownerId(), prepared.conversationId());
      executionPolicies.forNewEpoch(
          session.ownerId(), taskId, transition.next().budgetEpoch(), binding, initialOptions);
    }
    tasks.recordControlAction(taskId, operationId, kind, expectedRevision, instruction);
    return applyTransition(prepared.aggregate(), transition);
  }
}
