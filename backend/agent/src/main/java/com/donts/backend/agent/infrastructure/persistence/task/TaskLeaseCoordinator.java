package com.donts.backend.agent.infrastructure.persistence.task;

import com.donts.backend.agent.application.approval.dto.ProposalStatus;
import com.donts.backend.agent.application.conversation.dto.ConversationContextUsage;
import com.donts.backend.agent.application.conversation.dto.ConversationEventKind;
import com.donts.backend.agent.application.conversation.dto.EventPayload;
import com.donts.backend.agent.application.task.dto.ClaimedRunCandidate;
import com.donts.backend.agent.application.task.dto.ExpiredTaskRecoveryItem;
import com.donts.backend.agent.application.task.dto.RunInputBase;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.dto.TaskFinishCommit;
import com.donts.backend.agent.application.task.dto.TaskView;
import com.donts.backend.agent.domain.task.model.AgentTask;
import com.donts.backend.agent.domain.task.model.DeliveryAssessment;
import com.donts.backend.agent.domain.task.model.DeliveryRequirement;
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.agent.domain.task.model.TaskBlockerCode;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.domain.task.model.TaskTransition;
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
import java.util.UUID;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 任务领取、运行记录、租约心跳、终结数据库提交与过期状态恢复的纯持久化协作者。 */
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

  /** 任务状态控制协作者。 */
  private final TaskControlRepository control;

  Optional<ClaimedRunCandidate> claimTaskForRun() {
    // 1. 跳过已被其他调度器持有的会话锁，确保同一会话仅有一个活跃任务。
    String conversationId = tasks.claimConversation();
    if (conversationId == null) {
      return Optional.empty();
    }
    TaskRow row = tasks.nextQueued(conversationId);
    if (row == null) {
      return Optional.empty();
    }
    // 2. 通过领域聚合根执行 claim 迁移并以 CAS 提交递增的隔离令牌。
    String runId = UUID.randomUUID().toString();
    AgentTask aggregate = TaskControlRepository.toAggregate(row, approvals);
    TaskTransition transition = aggregate.claim(runId);
    AgentTask next = transition.next();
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
      return Optional.empty();
    }
    tasks.cancelRunningDelegations(row.getOwnerId(), row.getId());
    List<TaskView> historyCandidates = loadHistoryCandidates(row, conversationId);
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
            .historyCandidates(historyCandidates)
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
        previousOutput == null ? "" : previousOutput);
    TaskRow saved = control.requireTask(candidate.ownerId(), candidate.taskId());
    TaskView view = control.resolveView(saved);
    EventPayload payload = new EventPayload(view, null, null);
    events.append(saved, ConversationEventKind.TASK, payload);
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
        .previousOutput(previousOutput == null ? "" : previousOutput)
        .deliveryRequirements(requirements)
        .build();
  }

  boolean heartbeat(RunLease lease) {
    control.lockConversation(lease.ownerId(), lease.conversationId());
    String state = tasks.fenceStatus(lease.runId(), lease.fencing());
    TaskMetaRow task = tasks.findTaskMeta(lease.ownerId(), lease.taskId());
    if (task == null) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    if (!TaskStatus.RUNNING.getCode().equals(state)
        || task.goalRevision() != lease.goalRevision()) {
      return false;
    }
    TaskBudgetLimits limits =
        TaskBudgetLimitResolver.resolve(tasks.findBudgetPolicyByTask(lease.taskId()));
    return tasks.heartbeat(lease.runId(), limits.activeMillis()) == 1;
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
    tasks.cancelRunningDelegations(lease.ownerId(), lease.taskId());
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

  List<ExpiredTaskRecoveryItem> claimAndExpirePendingAndRuns() {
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
      tasks.forceTaskStatus(
          taskId, TaskStatus.BLOCKED.getCode(), null, TaskBlockerCode.PROPOSAL_EXPIRED.getCode());
      TaskRow saved = control.requireTask(original.getOwnerId(), taskId);
      items.add(
          new ExpiredTaskRecoveryItem(
              original.getOwnerId(),
              control.resolveView(saved),
              ConversationEventKind.APPROVAL,
              saved.getBlocker()));
    }
    // 2. 再处理已超过租约期限的活跃运行；仅终止确认失活的运行，不重放结果未知的写入。
    for (String taskId : tasks.expiredTaskIds()) {
      TaskRow original = tasks.findTask(taskId);
      if (original == null) {
        continue;
      }
      control.lockConversation(original.getOwnerId(), original.getConversationId());
      TaskRow locked = tasks.lockTask(taskId);
      TaskStatus nextStatus =
          TaskStatus.fromCode(locked.getStatus()) == TaskStatus.STOPPING
              ? TaskStatus.CANCELLED
              : TaskStatus.BLOCKED;
      TaskBudgetLimits limits =
          TaskBudgetLimitResolver.resolve(tasks.findBudgetPolicyByTask(taskId));
      if (tasks.expireRuns(taskId, nextStatus.getCode(), limits.activeMillis()) == 0) {
        continue;
      }
      StreamMessageSupport streamSupport = new StreamMessageSupport(streams, events);
      streamSupport.close(locked.getOwnerId(), taskId, locked.getConversationId());
      approvals.invalidate(taskId, TaskStatus.CANCELLED.getCode());
      String blocker =
          nextStatus == TaskStatus.BLOCKED ? TaskBlockerCode.EXECUTION_INTERRUPTED.getCode() : null;
      tasks.cancelRunningDelegations(locked.getOwnerId(), taskId);
      tasks.forceTaskStatus(taskId, nextStatus.getCode(), null, blocker);
      TaskRow saved = control.requireTask(locked.getOwnerId(), taskId);
      items.add(
          new ExpiredTaskRecoveryItem(
              locked.getOwnerId(),
              control.resolveView(saved),
              ConversationEventKind.TASK,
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

  private List<TaskView> loadHistoryCandidates(TaskRow row, String conversationId) {
    List<TaskRow> previousTasks = tasks.tasks(conversationId);
    List<TaskRow> candidates =
        previousTasks.stream()
            .filter(task -> !task.getId().equals(row.getId()))
            .filter(task -> task.getSupersededByTaskId() == null)
            .toList();
    Map<String, String> latestByTaskRevision = loadLatestStreamTexts(row.getOwnerId(), candidates);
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
