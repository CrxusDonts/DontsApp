package com.donts.backend.agent.infrastructure.persistence.task;

import com.donts.backend.agent.application.approval.dto.ProposalStatus;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationEventKind;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationMessageView;
import com.donts.backend.agent.application.conversation.cloud.dto.EventPayload;
import com.donts.backend.agent.application.conversation.dto.ConversationContextUsage;
import com.donts.backend.agent.application.task.cloud.dto.ClaimedRunCandidate;
import com.donts.backend.agent.application.task.cloud.dto.ExpiredTaskRecoveryItem;
import com.donts.backend.agent.application.task.cloud.dto.RunInputBase;
import com.donts.backend.agent.application.task.cloud.dto.TaskFinishCommit;
import com.donts.backend.agent.application.task.cloud.dto.TaskRunBinding;
import com.donts.backend.agent.application.task.cloud.dto.TaskView;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.cloud.model.AgentTask;
import com.donts.backend.agent.domain.task.cloud.model.DeliveryAssessment;
import com.donts.backend.agent.domain.task.cloud.model.TaskTransition;
import com.donts.backend.agent.domain.task.model.DeliveryRequirement;
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.agent.domain.task.model.TaskBlockerCode;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.infrastructure.persistence.approval.ApprovalMapper;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationEvents;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 任务运行绑定、终结数据库提交与超时审批处理的纯持久化协作者。 */
@Component
@RequiredArgsConstructor
class TaskLeaseCoordinator {
  /** 交付核验完成证据策略标识。 */
  private static final String DELIVERY_POLICY = "delivery_assessment_v2";

  /** 任务、运行与交付专属 Mapper。 */
  private final TaskMapper tasks;

  /** 流消息闭合与恢复文本读取 Mapper。 */
  private final TaskStreamMapper streams;

  /** 同事务会话事件追加器。 */
  private final ConversationEvents events;

  /** 审批提案状态查询与失效处理 Mapper。 */
  private final ApprovalMapper approvals;

  /** 任务交付存储协作者。 */
  private final TaskDeliveryStore deliveryStore;

  /** 后台分工以新的框架回合接回原主循环。 */
  private final TaskWake wakeups;

  /** 任务状态控制协作者。 */
  private final TaskControlRepository control;

  Optional<ClaimedRunCandidate> bindTaskForRun(TaskRunBinding binding) {
    // 1. 先锁归属会话，再核对当前预算周期与业务状态。已收尾的回合只补框架提交。
    String conversationId = binding.conversationId();
    control.lockConversation(binding.ownerId(), conversationId);
    TaskRow row = control.requireTask(binding.ownerId(), binding.taskId());
    if (!conversationId.equals(row.getConversationId())
        || row.getBudgetEpoch() != binding.budgetEpoch()
        || row.getSupersededByTaskId() != null) {
      return Optional.empty();
    }
    AgentTask aggregate = TaskControlRepository.toAggregate(row, approvals);
    boolean wake = binding.wakeId() != null && !binding.wakeId().equals(row.getWakeId());
    if (wake) {
      if (!wakeups.begin(binding, row)) {
        return Optional.empty();
      }
    } else if (aggregate.status() != TaskStatus.QUEUED
        && aggregate.status() != TaskStatus.RUNNING
        && aggregate.status() != TaskStatus.STOPPING) {
      return Optional.empty();
    }
    if (tasks.bindEpoch(binding) != 1) {
      throw new BusinessException(ErrorCode.AGENT_LEASE_LOST);
    }
    // 2. 重领只封存上一次运行与已写入的流，离线等待时间不进入活跃预算。
    if (aggregate.currentRunId() != null) {
      TaskBudgetLimits limits =
          TaskBudgetLimitResolver.resolve(tasks.findBudgetPolicyByTask(aggregate.id()));
      tasks.retireRun(aggregate.currentRunId(), limits.activeMillis());
      StreamMessageSupport streamSupport = new StreamMessageSupport(streams, events);
      streamSupport.close(aggregate.ownerId(), aggregate.id(), conversationId);
    }
    String runId = binding.runId();
    AgentTask next = aggregate.bindRun(runId, wake).next();
    int updated =
        tasks.casUpdateTask(
            aggregate.id(),
            aggregate.ownerId(),
            aggregate.goalRevision(),
            aggregate.fence(),
            next.goal(),
            next.goalRevision(),
            next.status().getCode(),
            next.fence(),
            next.sessionDigest(),
            next.budgetEpoch(),
            next.answer(),
            next.blocker(),
            true);
    if (updated != 1) {
      throw new BusinessException(ErrorCode.AGENT_LEASE_LOST);
    }
    ClaimedRunCandidate candidate =
        ClaimedRunCandidate.builder()
            .ownerId(row.getOwnerId())
            .conversationId(conversationId)
            .taskId(row.getId())
            .goalRevision(row.getGoalRevision())
            .fencing(next.fence())
            .sessionDigest(row.getSessionDigest())
            .budgetEpoch(row.getBudgetEpoch())
            .runId(runId)
            .expiresAt(binding.expiresAt())
            .archivedReply(wake ? wakeups.previous(row, binding.wakeId()) : null)
            .build();
    return Optional.of(candidate);
  }

  RunLease recordClaimedRun(ClaimedRunCandidate candidate, HistoryWindow frozenHistory) {
    HistoryWindow history = frozenHistory == null ? HistoryWindow.freeze(List.of()) : frozenHistory;
    String previousOutput =
        streams.latestStreamText(candidate.ownerId(), candidate.taskId(), candidate.goalRevision());
    tasks.insertRun(
        candidate.runId(),
        candidate.taskId(),
        candidate.fencing(),
        JsonUtils.toJson(history.exchanges()),
        history.omitted(),
        candidate.budgetEpoch(),
        candidate.goalRevision(),
        previousOutput == null ? "" : previousOutput,
        candidate.expiresAt());
    TaskRow saved = control.requireTask(candidate.ownerId(), candidate.taskId());
    TaskView view = control.resolveView(saved);
    // 旧答复归档与新运行投影必须同帧可见；审批恢复和重新领取只发布任务。
    ConversationMessageView reply = candidate.archivedReply();
    EventPayload payload = EventPayload.builder().task(view).message(reply).build();
    events.append(
        saved, reply == null ? ConversationEventKind.TASK : ConversationEventKind.MESSAGE, payload);
    return RunLease.builder()
        .runId(candidate.runId())
        .taskId(candidate.taskId())
        .conversationId(candidate.conversationId())
        .ownerId(candidate.ownerId())
        .sessionDigest(candidate.sessionDigest())
        .fencing(candidate.fencing())
        .goalRevision(candidate.goalRevision())
        .build();
  }

  RunInputBase loadRunInputBase(RunLease lease) {
    TaskRow row = control.requireTask(lease.ownerId(), lease.taskId());
    String previousOutput =
        streams.latestStreamText(lease.ownerId(), lease.taskId(), lease.goalRevision());
    List<DeliveryRequirement> requirements =
        deliveryStore.deliveryRequirements(lease.ownerId(), lease.taskId(), lease.goalRevision());
    return RunInputBase.builder()
        .goal(row.getGoal())
        .modelId(row.getModelId())
        .modelVersion(row.getModelVersion())
        .budgetEpoch(row.getBudgetEpoch())
        .workflow(row.workflowSource())
        .activatedSkills(row.parsedActivatedSkills())
        .background(wakeups.load(row))
        .previousOutput(previousOutput == null ? "" : previousOutput)
        .deliveryRequirements(requirements)
        .build();
  }

  TaskFinishCommit commitRunCompletion(
      RunLease lease, DeliveryAssessment assessment, String forcedBlocker) {
    // 1. 固定先锁会话再校验运行租约；租约已过期或已被接管时静默返回，拒绝迟到结果。
    control.lockConversation(lease.ownerId(), lease.conversationId());
    String state = tasks.fenceStatus(lease.runId(), lease.fencing());
    if (state == null) {
      return TaskFinishCommit.builder().skipped(true).build();
    }
    TaskRow locked = control.requireTask(lease.ownerId(), lease.taskId());
    AgentTask aggregate = TaskControlRepository.toAggregate(locked, approvals);
    // 2. 调用领域聚合根判定合法终态或重排意图，并按需落库本轮逐项交付结果。
    TaskTransition transition =
        aggregate.finish(
            lease.runId(), lease.fencing(), lease.goalRevision(), assessment, forcedBlocker);
    AgentTask next = transition.next();
    if (assessment != null
        && !assessment.items().isEmpty()
        && aggregate.status() != TaskStatus.STOPPING
        && aggregate.goalRevision() == lease.goalRevision()) {
      deliveryStore.upsertDeliveryItemsInternal(
          lease.ownerId(),
          lease.taskId(),
          lease.goalRevision(),
          assessment.requirements(),
          assessment.items());
    }
    // 3. 闭合流、执行任务 CAS 更新、保存完成结果、推进运行终态并更新会话引用。
    StreamMessageSupport streamSupport = new StreamMessageSupport(streams, events);
    streamSupport.close(lease);
    int updated =
        tasks.casUpdateTask(
            aggregate.id(),
            aggregate.ownerId(),
            aggregate.goalRevision(),
            aggregate.fence(),
            next.goal(),
            next.goalRevision(),
            next.status().getCode(),
            next.fence(),
            next.sessionDigest(),
            next.budgetEpoch(),
            next.answer(),
            next.blocker(),
            true);
    if (updated != 1) {
      throw new BusinessException(ErrorCode.AGENT_LEASE_LOST);
    }
    if (transition.invalidatesDelegations(aggregate)) {
      tasks.cancelRunningDelegations(lease.ownerId(), lease.taskId());
    }
    if (transition.invalidatePendingProposals()) {
      approvals.invalidate(lease.taskId(), TaskStatus.CANCELLED.getCode());
    }
    if (next.status() == TaskStatus.COMPLETED
        && next.answer() != null
        && !next.answer().isBlank()) {
      Map<String, Object> completionEvidence =
          Map.of(
              "revision", lease.goalRevision(), "deterministic", true, "policy", DELIVERY_POLICY);
      tasks.insertTaskResult(
          lease.taskId(),
          lease.goalRevision(),
          next.answer(),
          JsonUtils.toJson(completionEvidence));
    }
    TaskBudgetLimits limits =
        TaskBudgetLimitResolver.resolve(tasks.findBudgetPolicyByTask(lease.taskId()));
    tasks.finishRun(lease.runId(), toRunTerminalStatus(next.status()), limits.activeMillis());
    control.upsertTaskReference(
        lease.ownerId(),
        lease.conversationId(),
        lease.taskId(),
        next.goalRevision(),
        next.goal(),
        next.status().getCode());
    TaskRow saved = control.requireTask(lease.ownerId(), lease.taskId());
    TaskView view = control.resolveView(saved);
    return TaskFinishCommit.builder()
        .skipped(false)
        .view(view)
        .nextStatus(next.status())
        .nextGoalRevision(next.goalRevision())
        .nextGoal(next.goal())
        .nextAnswer(next.answer())
        .nextSessionDigest(next.sessionDigest())
        .eventIntent(transition.eventIntent())
        .blocker(next.blocker())
        .requeue(transition.requeue())
        .build();
  }

  List<ExpiredTaskRecoveryItem> expireProposals() {
    List<ExpiredTaskRecoveryItem> items = new ArrayList<>();
    // 1. 先处理超时的待审批提案，将其标记过期并阻塞等待中的任务。
    for (String taskId : approvals.expiredTasks()) {
      TaskRow original = tasks.findTask(taskId);
      if (original == null) {
        continue;
      }
      control.lockConversation(original.getOwnerId(), original.getConversationId());
      TaskRow current = control.requireTask(original.getOwnerId(), taskId);
      if (TaskStatus.fromCode(current.getStatus()) != TaskStatus.WAITING_CONFIRMATION) {
        continue;
      }
      approvals.invalidate(taskId, ProposalStatus.EXPIRED.getCode());
      tasks.blockTask(original.getOwnerId(), taskId, TaskBlockerCode.PROPOSAL_EXPIRED.getCode());
      TaskRow saved = control.requireTask(original.getOwnerId(), taskId);
      items.add(
          new ExpiredTaskRecoveryItem(
              original.getOwnerId(),
              control.resolveView(saved),
              ConversationEventKind.APPROVAL,
              saved.getBlocker()));
    }
    return items;
  }

  void appendRecoveryEvent(
      String ownerId,
      String taskId,
      TaskView view,
      ConversationEventKind eventKind,
      String blocker,
      ConversationContextUsage contextUsage) {
    TaskRow saved = control.requireTask(ownerId, taskId);
    EventPayload payload =
        EventPayload.builder().task(view).code(blocker).contextUsage(contextUsage).build();
    events.append(saved, eventKind, payload);
  }

  List<TaskView> historyCandidates(ClaimedRunCandidate candidate) {
    List<TaskRow> previousTasks = tasks.tasks(candidate.conversationId());
    List<TaskRow> candidates =
        previousTasks.stream()
            .filter(task -> candidate.ownerId().equals(task.getOwnerId()))
            .filter(task -> !task.getId().equals(candidate.taskId()))
            .filter(task -> task.getSupersededByTaskId() == null)
            .toList();
    Map<String, String> latestByTaskRevision =
        loadLatestStreamTexts(candidate.ownerId(), candidates);
    return candidates.stream().map(task -> historyView(task, latestByTaskRevision)).toList();
  }

  private Map<String, String> loadLatestStreamTexts(String ownerId, List<TaskRow> candidates) {
    if (candidates.isEmpty()) {
      return Map.of();
    }
    List<String> taskIds = candidates.stream().map(TaskRow::getId).distinct().toList();
    List<LatestStreamTextRow> rows = streams.latestStreamTexts(ownerId, taskIds);
    if (rows == null || rows.isEmpty()) {
      return Map.of();
    }
    Map<String, String> index = new HashMap<>(rows.size() * 2);
    for (LatestStreamTextRow item : rows) {
      if (item != null && item.taskId() != null) {
        index.put(streamTextKey(item.taskId(), item.goalRevision()), item.content());
      }
    }
    return index;
  }

  private static String streamTextKey(String taskId, long goalRevision) {
    return taskId + ":" + goalRevision;
  }

  private static TaskView historyView(TaskRow row, Map<String, String> latestByTaskRevision) {
    TaskView view = row.view();
    String latest = latestByTaskRevision.get(streamTextKey(row.getId(), row.getGoalRevision()));
    TaskView.TaskViewBuilder builder = view.toBuilder();
    return builder.currentText(latest == null ? "" : latest).build();
  }

  private static String toRunTerminalStatus(TaskStatus nextStatus) {
    return switch (nextStatus) {
      case COMPLETED -> TaskStatus.COMPLETED.getCode();
      case CANCELLED -> TaskStatus.CANCELLED.getCode();
      default -> TaskStatus.BLOCKED.getCode();
    };
  }
}
