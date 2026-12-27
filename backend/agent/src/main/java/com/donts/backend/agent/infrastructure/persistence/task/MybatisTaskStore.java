package com.donts.backend.agent.infrastructure.persistence.task;

import com.donts.backend.agent.application.conversation.cloud.dto.ConversationEventKind;
import com.donts.backend.agent.application.conversation.dto.ConversationContextUsage;
import com.donts.backend.agent.application.model.dto.ModelView;
import com.donts.backend.agent.application.task.cloud.dto.ClaimedRunCandidate;
import com.donts.backend.agent.application.task.cloud.dto.EnqueueTaskCommand;
import com.donts.backend.agent.application.task.cloud.dto.ExpiredTaskRecoveryItem;
import com.donts.backend.agent.application.task.cloud.dto.PreparedControlAction;
import com.donts.backend.agent.application.task.cloud.dto.PreparedQueueAction;
import com.donts.backend.agent.application.task.cloud.dto.QueueAction;
import com.donts.backend.agent.application.task.cloud.dto.RunInputBase;
import com.donts.backend.agent.application.task.cloud.dto.TaskAdmissionRecord;
import com.donts.backend.agent.application.task.cloud.dto.TaskFinishCommit;
import com.donts.backend.agent.application.task.cloud.dto.TaskRunBinding;
import com.donts.backend.agent.application.task.cloud.dto.TaskTransitionCommit;
import com.donts.backend.agent.application.task.cloud.dto.TaskView;
import com.donts.backend.agent.application.task.cloud.port.TaskStore;
import com.donts.backend.agent.application.task.cloud.port.TaskViewHydrator;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.cloud.model.AgentTask;
import com.donts.backend.agent.domain.task.cloud.model.DeliveryAssessment;
import com.donts.backend.agent.domain.task.cloud.model.TaskActionKind;
import com.donts.backend.agent.domain.task.cloud.model.TaskEventIntent;
import com.donts.backend.agent.domain.task.cloud.model.TaskTransition;
import com.donts.backend.agent.domain.task.model.ApprovalMode;
import com.donts.backend.agent.domain.task.model.DeliveryItem;
import com.donts.backend.agent.domain.task.model.DeliveryRequirement;
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.agent.infrastructure.persistence.approval.ApprovalMapper;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import java.util.List;
import java.util.Optional;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

/**
 * 任务聚合、准入行写入、运行记录与逐项交付的纯 MyBatis 持久化适配器（不含跨存储编排与事件监听实现）。
 */
@Repository
@RequiredArgsConstructor
public class MybatisTaskStore implements TaskStore {
  /** 任务、运行与交付专属 Mapper。 */
  private final TaskMapper tasks;

  /** 审批提案查询 Mapper（仅用于组装领域聚合标志位）。 */
  private final ApprovalMapper approvals;

  /** 可选注入的任务视图跨模块资产水合端口。 */
  private final TaskViewHydrator taskViewHydrator;

  /** 任务准入纯持久化协作者。 */
  private final TaskAdmissionRepository admission;

  /** 任务控制状态迁移纯持久化协作者。 */
  private final TaskControlRepository control;

  /** 任务领取与运行生命周期纯持久化协作者。 */
  private final TaskLeaseCoordinator leaseCoordinator;

  /** 任务交付存储协作者。 */
  private final TaskDeliveryStore deliveryStore;

  @Override
  @Transactional
  public void lockConversation(String ownerId, String conversationId) {
    control.lockConversation(ownerId, conversationId);
  }

  @Override
  public void requireConversationExists(String ownerId, String conversationId) {
    control.requireConversationExists(ownerId, conversationId);
  }

  @Override
  public ApprovalMode conversationApprovalMode(String ownerId, String conversationId) {
    return admission.conversationApprovalMode(ownerId, conversationId);
  }

  @Override
  public boolean atConversationLimit(String ownerId, String conversationId) {
    return admission.atConversationLimit(ownerId, conversationId);
  }

  @Override
  public Optional<TaskAdmissionRecord> findAdmission(
      String ownerId, String conversationId, String operationId) {
    return admission.findAdmission(ownerId, conversationId, operationId);
  }

  @Override
  @Transactional
  public String insertAdmittedTask(
      EnqueueTaskCommand command, ModelView model, List<String> contextIds) {
    return admission.insertAdmittedTask(command, model, contextIds);
  }

  @Override
  @Transactional
  public void finalizeAdmittedTask(
      String ownerId, String taskId, TaskView view, ConversationContextUsage contextUsage) {
    admission.finalizeAdmittedTask(ownerId, taskId, view, contextUsage);
  }

  @Override
  public Optional<TaskView> findView(String ownerId, String taskId) {
    TaskRow row = tasks.task(ownerId, taskId);
    return Optional.ofNullable(row).map(control::resolveView);
  }

  @Override
  public List<TaskView> listViews(String ownerId, String conversationId) {
    control.requireConversationExists(ownerId, conversationId);
    List<TaskRow> rows = tasks.tasks(conversationId);
    return TaskViewHydrator.hydrateAllOrBase(
        taskViewHydrator,
        ownerId,
        rows.stream().map(TaskRow::view).toList(),
        rows.stream().map(TaskRow::assetRef).toList());
  }

  @Override
  public List<TaskView> findContextUsageTasks(String ownerId, String conversationId) {
    List<TaskContextRow> rows = tasks.findContextUsageTasks(ownerId, conversationId);
    if (rows == null || rows.isEmpty()) {
      return List.of();
    }
    return rows.stream().map(TaskContextRow::toView).toList();
  }

  @Override
  public AgentTask loadAggregate(String ownerId, String taskId) {
    return TaskControlRepository.toAggregate(control.requireTask(ownerId, taskId), approvals);
  }

  @Override
  @Transactional
  public AgentTask lockForCancel(String ownerId, String taskId) {
    return control.lockForCancel(ownerId, taskId);
  }

  @Override
  @Transactional
  public PreparedControlAction prepareControlAction(
      SessionReference session,
      String taskId,
      String operationId,
      long expectedRevision,
      TaskActionKind kind,
      String instruction) {
    return control.prepareControlAction(
        session, taskId, operationId, expectedRevision, kind, instruction);
  }

  @Override
  @Transactional
  public void recordControlAction(
      String taskId,
      String operationId,
      TaskActionKind kind,
      long expectedRevision,
      String instruction) {
    control.recordControlAction(taskId, operationId, kind, expectedRevision, instruction);
  }

  @Override
  @Transactional
  public TaskTransitionCommit commitTransition(
      AgentTask previous,
      TaskTransition transition,
      List<DeliveryRequirement> nextRevisionRequirements) {
    return control.commitTransition(previous, transition, nextRevisionRequirements);
  }

  @Override
  @Transactional
  public void appendTaskTransitionEvent(
      String ownerId,
      String taskId,
      TaskView view,
      TaskEventIntent intent,
      String blocker,
      ConversationContextUsage contextUsage) {
    control.appendTransitionEvent(ownerId, taskId, view, intent, blocker, contextUsage);
  }

  @Override
  @Transactional
  public PreparedQueueAction prepareQueueAction(
      SessionReference session, String taskId, QueueAction action) {
    return control.prepareQueueAction(session, taskId, action);
  }

  @Override
  @Transactional
  public void recordQueueAction(
      String taskId,
      String operationId,
      String kind,
      long goalRevision,
      String targetTaskId,
      Long targetGoalRevision) {
    control.recordQueueAction(
        taskId, operationId, kind, goalRevision, targetTaskId, targetGoalRevision);
  }

  @Override
  @Transactional
  public Optional<ClaimedRunCandidate> bindTaskForRun(TaskRunBinding binding) {
    return leaseCoordinator.bindTaskForRun(binding);
  }

  @Override
  @Transactional(readOnly = true)
  public List<TaskView> historyCandidates(ClaimedRunCandidate candidate) {
    return leaseCoordinator.historyCandidates(candidate);
  }

  @Override
  @Transactional
  public RunLease recordClaimedRun(ClaimedRunCandidate candidate, HistoryWindow frozenHistory) {
    return leaseCoordinator.recordClaimedRun(candidate, frozenHistory);
  }

  @Override
  @Transactional(readOnly = true)
  public RunInputBase loadRunInputBase(RunLease lease) {
    return leaseCoordinator.loadRunInputBase(lease);
  }

  @Override
  @Transactional
  public TaskFinishCommit commitRunCompletion(
      RunLease lease, DeliveryAssessment assessment, String forcedBlocker) {
    return leaseCoordinator.commitRunCompletion(lease, assessment, forcedBlocker);
  }

  @Override
  @Transactional
  public List<ExpiredTaskRecoveryItem> expireProposals() {
    return leaseCoordinator.expireProposals();
  }

  @Override
  @Transactional
  public void appendRecoveryEvent(
      String ownerId,
      String taskId,
      TaskView view,
      ConversationEventKind eventKind,
      String blocker,
      ConversationContextUsage contextUsage) {
    leaseCoordinator.appendRecoveryEvent(ownerId, taskId, view, eventKind, blocker, contextUsage);
  }

  @Override
  public List<DeliveryRequirement> deliveryRequirements(
      String ownerId, String taskId, long goalRevision) {
    return deliveryStore.deliveryRequirements(ownerId, taskId, goalRevision);
  }

  @Override
  public List<DeliveryItem> deliveries(String ownerId, String taskId, long goalRevision) {
    return deliveryStore.deliveries(ownerId, taskId, goalRevision);
  }

  @Override
  @Transactional
  public void saveDeliveries(
      RunLease lease, List<DeliveryRequirement> requirements, List<DeliveryItem> items) {
    deliveryStore.saveDeliveries(lease, requirements, items);
  }

  @Override
  @Transactional
  public void saveInitialDeliveries(
      String ownerId, String taskId, long goalRevision, List<DeliveryRequirement> requirements) {
    deliveryStore.saveInitialDeliveries(ownerId, taskId, goalRevision, requirements);
  }

  @Override
  @Transactional
  public void recordActivatedSkill(RunLease lease, String skillName) {
    if (lease == null || skillName == null || skillName.isBlank()) {
      return;
    }
    tasks.appendActivatedSkill(lease.ownerId(), lease.taskId(), skillName.strip());
  }
}
