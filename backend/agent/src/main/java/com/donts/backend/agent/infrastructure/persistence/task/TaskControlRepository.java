package com.donts.backend.agent.infrastructure.persistence.task;

import com.donts.backend.agent.application.conversation.dto.ConversationContextUsage;
import com.donts.backend.agent.application.conversation.dto.ConversationEventKind;
import com.donts.backend.agent.application.conversation.dto.EventPayload;
import com.donts.backend.agent.application.task.dto.PreparedControlAction;
import com.donts.backend.agent.application.task.dto.PreparedQueueAction;
import com.donts.backend.agent.application.task.dto.QueueAction;
import com.donts.backend.agent.application.task.dto.TaskTransitionCommit;
import com.donts.backend.agent.application.task.dto.TaskView;
import com.donts.backend.agent.application.task.port.TaskViewHydrator;
import com.donts.backend.agent.domain.task.model.AgentTask;
import com.donts.backend.agent.domain.task.model.DeliveryRequirement;
import com.donts.backend.agent.domain.task.model.TaskActionKind;
import com.donts.backend.agent.domain.task.model.TaskEventIntent;
import com.donts.backend.agent.domain.task.model.TaskRef;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.domain.task.model.TaskTransition;
import com.donts.backend.agent.infrastructure.persistence.approval.ApprovalMapper;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationEvents;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationMapper;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationReferenceRegistrar;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationReferenceRow;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import java.util.List;
import java.util.Objects;
import java.util.UUID;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 任务 CAS 状态迁移、控制动作（steer/edit/resume/queueAction/cancel）与通用聚合/引用纯持久化协作者。 */
@Component
@RequiredArgsConstructor
class TaskControlRepository {
  /** 任务引用标题最大截取长度。 */
  private static final int MAX_REF_TITLE_LENGTH = 160;

  /** 任务、运行与交付专属 Mapper。 */
  private final TaskMapper tasks;

  /** 会话行锁、消息绑定与引用索引 Mapper。 */
  private final ConversationMapper conversations;

  /** 流消息闭合与恢复文本读取 Mapper。 */
  private final TaskStreamMapper streams;

  /** 同事务会话事件追加器。 */
  private final ConversationEvents events;

  /** 审批提案状态查询与失效处理 Mapper。 */
  private final ApprovalMapper approvals;

  /** 可选注入的任务视图跨模块资产水合端口。 */
  private final TaskViewHydrator taskViewHydrator;

  /** 任务交付存储协作者。 */
  private final TaskDeliveryStore deliveryStore;

  PreparedControlAction prepareControlAction(
      SessionReference session,
      String taskId,
      String operationId,
      long expectedRevision,
      TaskActionKind kind,
      String instruction) {
    // 1. 锁定所属会话后先检查 agent_task_actions 幂等记录，重复提交直接返回当前视图。
    TaskRow original = requireTask(session.ownerId(), taskId);
    lockConversation(session.ownerId(), original.getConversationId());
    TaskRow locked = requireTask(session.ownerId(), taskId);
    ActionRow duplicate = tasks.action(taskId, operationId);
    if (duplicate != null) {
      if (!duplicate.kind().equals(kind.getCode())
          || duplicate.baseRevision() != expectedRevision
          || !Objects.equals(duplicate.instruction(), instruction)) {
        throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
      }
      return new PreparedControlAction(resolveView(locked), null, null, locked.getConversationId());
    }
    // 2. 用锁定后的任务事实重建领域聚合，并校验修订与状态迁移。
    AgentTask aggregate = toAggregate(locked, approvals);
    TaskTransition transition =
        switch (kind) {
          case STEER -> aggregate.steer(expectedRevision, instruction, session.digest());
          case EDIT -> aggregate.editQueued(expectedRevision, instruction, session.digest());
          case RESUME -> aggregate.resume(expectedRevision, session.digest());
        };
    return new PreparedControlAction(null, aggregate, transition, locked.getConversationId());
  }

  void recordControlAction(
      String taskId,
      String operationId,
      TaskActionKind kind,
      long expectedRevision,
      String instruction) {
    tasks.insertAction(taskId, operationId, kind.getCode(), expectedRevision, instruction);
  }

  TaskTransitionCommit commitTransition(
      AgentTask previous,
      TaskTransition transition,
      List<DeliveryRequirement> nextRevisionRequirements) {
    // 1. 先按归属锁会话，再按原修订和原 fencing 执行条件 CAS 更新。
    lockConversation(previous.ownerId(), previous.conversationId());
    AgentTask next = transition.next();
    if (transition.eventIntent() == TaskEventIntent.NONE && next.equals(previous)) {
      TaskView unchanged = resolveView(requireTask(previous.ownerId(), previous.id()));
      return new TaskTransitionCommit(
          unchanged, TaskEventIntent.NONE, next.blocker(), false, false);
    }
    boolean clearAction =
        next.status() == TaskStatus.QUEUED
            || next.status() == TaskStatus.RUNNING
            || next.status() == TaskStatus.COMPLETED
            || next.status() == TaskStatus.BLOCKED
            || next.status() == TaskStatus.CANCELLED;
    int updated =
        tasks.casUpdateTask(
            previous.id(),
            previous.ownerId(),
            previous.goalRevision(),
            previous.fence(),
            next.goal(),
            next.goalRevision(),
            next.status().getCode(),
            next.fence(),
            next.sessionDigest(),
            next.budgetEpoch(),
            next.answer(),
            next.blocker(),
            clearAction);
    if (updated != 1) {
      ErrorCode conflict =
          previous.status() == TaskStatus.RUNNING && next.currentRunId() == null
              ? ErrorCode.AGENT_LEASE_LOST
              : ErrorCode.OPERATION_CONFLICT;
      throw new BusinessException(conflict);
    }
    if (next.status() == TaskStatus.STOPPING
        || next.status() == TaskStatus.CANCELLED
        || previous.goalRevision() != next.goalRevision()
        || previous.budgetEpoch() != next.budgetEpoch()
        || !Objects.equals(previous.sessionDigest(), next.sessionDigest())) {
      tasks.cancelRunningDelegations(previous.ownerId(), previous.id());
    }
    // 2. 在同一事务内执行迁移要求附带的提案作废、流闭合与新目标修订初始交付项初始化。
    if (transition.invalidatePendingProposals()) {
      approvals.invalidate(previous.id(), TaskStatus.CANCELLED.getCode());
    }
    if (transition.closeActiveStream()) {
      StreamMessageSupport streamSupport = new StreamMessageSupport(streams, events);
      streamSupport.close(previous.ownerId(), previous.id(), previous.conversationId());
    }
    if (next.goalRevision() > previous.goalRevision()
        && nextRevisionRequirements != null
        && !nextRevisionRequirements.isEmpty()) {
      deliveryStore.saveInitialDeliveries(
          previous.ownerId(), next.id(), next.goalRevision(), nextRevisionRequirements);
    }
    upsertTaskReference(
        previous.ownerId(),
        previous.conversationId(),
        previous.id(),
        next.goalRevision(),
        next.goal(),
        next.status().getCode());
    TaskRow saved = requireTask(previous.ownerId(), previous.id());
    TaskView view = resolveView(saved);
    return new TaskTransitionCommit(
        view,
        transition.eventIntent(),
        next.blocker(),
        transition.requeue(),
        isTerminalStatus(view.status()));
  }

  PreparedQueueAction prepareQueueAction(
      SessionReference session, String taskId, QueueAction action) {
    String ownerId = session.ownerId();
    TaskRow original = requireTask(ownerId, taskId);
    String conversationId = original.getConversationId();
    // 领取、审批和 steer 共用会话锁，锁内重读保证来源尚未运行。
    lockConversation(ownerId, conversationId);
    TaskRow source = requireTask(ownerId, taskId);
    boolean apply = action.appliesToRunningTask();
    String kind = apply ? "queue_apply" : "queue_withdraw";
    ActionRow duplicate = tasks.action(taskId, action.operationId());
    if (duplicate != null) {
      if (!kind.equals(duplicate.kind())
          || duplicate.baseRevision() != action.goalRevision()
          || !Objects.equals(duplicate.targetTaskId(), action.targetTaskId())
          || !Objects.equals(duplicate.targetGoalRevision(), action.targetGoalRevision())) {
        throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
      }
      return new PreparedQueueAction(
          resolveView(source), null, source.getGoal(), conversationId, kind);
    }
    if (!source.canManageQueuedTask()
        || source.getGoalRevision() != action.goalRevision()
        || (apply && !source.canApplyQueuedText())) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    if (apply) {
      TaskRow target = requireTask(ownerId, action.targetTaskId());
      if (!conversationId.equals(target.getConversationId())) {
        throw new BusinessException(ErrorCode.NOT_FOUND);
      }
      if (!TaskStatus.RUNNING.getCode().equals(target.getStatus())) {
        throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
      }
    }
    String disposition = apply ? "applied" : "removed";
    if (tasks.markQueueDisposition(ownerId, taskId, action.goalRevision(), disposition) != 1) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    AgentTask aggregate = toAggregate(source, approvals);
    return new PreparedQueueAction(null, aggregate, source.getGoal(), conversationId, kind);
  }

  void recordQueueAction(
      String taskId,
      String operationId,
      String kind,
      long goalRevision,
      String targetTaskId,
      Long targetGoalRevision) {
    tasks.insertQueueAction(
        taskId, operationId, kind, goalRevision, targetTaskId, targetGoalRevision);
  }

  AgentTask lockForCancel(String ownerId, String taskId) {
    TaskRow original = requireTask(ownerId, taskId);
    lockConversation(ownerId, original.getConversationId());
    TaskRow locked = requireTask(ownerId, taskId);
    AgentTask aggregate = toAggregate(locked, approvals);
    if (aggregate.status() == TaskStatus.COMPLETED
        && tasks.hasPendingDelegations(ownerId, taskId)) {
      return aggregate.toBuilder().hasPendingDelegations(true).build();
    }
    return aggregate;
  }

  /** 在途外部写入影响整个任务，待审批状态只约束当前目标修订。 */
  static AgentTask toAggregate(TaskRow row, ApprovalMapper approvals) {
    return row.toAggregate(
        approvals.hasInFlightExternalAction(row.getId()),
        approvals.pending(row.getId(), row.getGoalRevision()));
  }

  TaskView resolveView(TaskRow row) {
    if (row == null) {
      return null;
    }
    return TaskViewHydrator.hydrateOneOrBase(
        taskViewHydrator, row.getOwnerId(), row.view(), row.assetRef());
  }

  TaskRow requireTask(String ownerId, String taskId) {
    TaskRow row = tasks.task(ownerId, taskId);
    if (row == null) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    return row;
  }

  void requireConversationExists(String ownerId, String conversationId) {
    if (conversations.conversationSequence(ownerId, conversationId) == null) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
  }

  void lockConversation(String ownerId, String conversationId) {
    if (conversations.lockConversation(ownerId, conversationId) == null) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
  }

  void upsertTaskReference(
      String ownerId,
      String conversationId,
      String taskId,
      long goalRevision,
      String goal,
      String status) {
    TaskRef ref = new TaskRef(taskId, goalRevision);
    String title =
        goal != null && goal.length() > MAX_REF_TITLE_LENGTH
            ? goal.substring(0, MAX_REF_TITLE_LENGTH)
            : goal == null || goal.isBlank() ? taskId : goal;
    ConversationReferenceRow row =
        ConversationReferenceRow.builder()
            .id(UUID.randomUUID().toString())
            .ownerId(ownerId)
            .conversationId(conversationId)
            .refType(ref.refType())
            .objectKey(ref.objectKey())
            .sourceTaskId(taskId)
            .goalRevision(goalRevision)
            .versionLabel("r" + goalRevision)
            .title(title)
            .status(status)
            .refJson(JsonUtils.toJson(ref))
            .build();
    ConversationReferenceRegistrar referenceRegistrar =
        new ConversationReferenceRegistrar(conversations);
    referenceRegistrar.upsertReference(row);
  }

  void appendTransitionEvent(
      String ownerId,
      String taskId,
      TaskView view,
      TaskEventIntent intent,
      String blocker,
      ConversationContextUsage contextUsage) {
    if (intent == null || intent == TaskEventIntent.NONE) {
      return;
    }
    TaskRow saved = requireTask(ownerId, taskId);
    ConversationEventKind kind =
        switch (intent) {
          case TASK -> ConversationEventKind.TASK;
          case APPROVAL -> ConversationEventKind.APPROVAL;
          case DELIVERY -> ConversationEventKind.DELIVERY;
          case RESULT -> ConversationEventKind.RESULT;
          case ERROR -> ConversationEventKind.ERROR;
          case NONE -> ConversationEventKind.TASK;
        };
    EventPayload payload =
        EventPayload.builder().task(view).code(blocker).contextUsage(contextUsage).build();
    events.append(saved, kind, payload);
  }

  static boolean isTerminalStatus(String status) {
    return TaskStatus.COMPLETED.getCode().equals(status)
        || TaskStatus.BLOCKED.getCode().equals(status)
        || TaskStatus.CANCELLED.getCode().equals(status);
  }
}
