package com.donts.backend.agent.application.task.cloud.port;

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
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import java.util.List;
import java.util.Optional;

/**
 * 任务主表、运行租约、控制动作与逐项交付的纯持久化端口（跨存储与跨模块编排位于应用层 {@code TaskCoordinator}）。
 */
public interface TaskStore {
  /** 在会话行锁内串行化任务准入、状态迁移与控制操作。 */
  void lockConversation(String ownerId, String conversationId);

  /** 校验所属会话存在，否则抛出 NOT_FOUND。 */
  void requireConversationExists(String ownerId, String conversationId);

  /** 读取会话当前生效的审批模式。 */
  ApprovalMode conversationApprovalMode(String ownerId, String conversationId);

  /** 在所属会话行锁内检查普通任务准入的累计数量上限。 */
  boolean atConversationLimit(String ownerId, String conversationId);

  /** 按会话与操作幂等键查询已准入任务快照记录。 */
  Optional<TaskAdmissionRecord> findAdmission(
      String ownerId, String conversationId, String operationId);

  /** 插入任务行和初始交付要求，关联消息、材料、引用与占位标题，返回供冻结依赖使用的任务标识。 */
  String insertAdmittedTask(EnqueueTaskCommand command, ModelView model, List<String> contextIds);

  /** 在任务创建事务末期追加 TASK 事件（可选附带替换前任务关联的最新上下文占用）。 */
  void finalizeAdmittedTask(
      String ownerId, String taskId, TaskView view, ConversationContextUsage contextUsage);

  /** 按可信账号与任务标识查询单个任务公开投影。 */
  Optional<TaskView> findView(String ownerId, String taskId);

  /** 查询指定会话下按创建时间排序的任务公开投影列表。 */
  List<TaskView> listViews(String ownerId, String conversationId);

  /** 查询会话上下文占用计算所需的轻量任务投影列表。 */
  List<TaskView> findContextUsageTasks(String ownerId, String conversationId);

  /** 载入任务聚合根以执行纯领域状态迁移。 */
  AgentTask loadAggregate(String ownerId, String taskId);

  /** 锁定会话并重读任务聚合，校验不存在时抛出 NOT_FOUND。 */
  AgentTask lockForCancel(String ownerId, String taskId);

  /** 锁定会话并检查动作幂等记录，首次执行时返回待校验/提交的任务聚合与状态迁移。 */
  PreparedControlAction prepareControlAction(
      SessionReference session,
      String taskId,
      String operationId,
      long expectedRevision,
      TaskActionKind kind,
      String instruction);

  /** 写入控制动作幂等记录。 */
  void recordControlAction(
      String taskId,
      String operationId,
      TaskActionKind kind,
      long expectedRevision,
      String instruction);

  /** 在会话锁内执行 CAS 任务更新、提案作废、流闭合、新修订交付初始化与引用更新。 */
  TaskTransitionCommit commitTransition(
      AgentTask previous,
      TaskTransition transition,
      List<DeliveryRequirement> nextRevisionRequirements);

  /** 追加任务状态迁移对应的会话事件（附带应用层计算的可选上下文占用）。 */
  void appendTaskTransitionEvent(
      String ownerId,
      String taskId,
      TaskView view,
      TaskEventIntent intent,
      String blocker,
      ConversationContextUsage contextUsage);

  /** 锁定会话并校验首次排队任务的撤回/补充幂等状态与处置条件。 */
  PreparedQueueAction prepareQueueAction(
      SessionReference session, String taskId, QueueAction action);

  /** 写入排队动作幂等记录。 */
  void recordQueueAction(
      String taskId,
      String operationId,
      String kind,
      long goalRevision,
      String targetTaskId,
      Long targetGoalRevision);

  /** 绑定由框架持有的任务执行权。 */
  Optional<ClaimedRunCandidate> bindTaskForRun(TaskRunBinding binding);

  /** 仅在已绑定的目标首次冻结上下文时读取同会话历史与最新流文本。 */
  List<TaskView> historyCandidates(ClaimedRunCandidate candidate);

  /** 写入本次运行记录并追加 TASK 事件，签发轻量化运行租约。 */
  RunLease recordClaimedRun(ClaimedRunCandidate candidate, HistoryWindow frozenHistory);

  /** 读取单次运行所需的任务、流恢复文本与交付要求基础快照。 */
  RunInputBase loadRunInputBase(RunLease lease);

  /** 在最终事务内复查租约围栏、保存逐项交付并推进任务与运行终态。 */
  TaskFinishCommit commitRunCompletion(
      RunLease lease, DeliveryAssessment assessment, String forcedBlocker);

  /** 批量过期超时待批提案，返回待补发事件的终态任务条目。 */
  List<ExpiredTaskRecoveryItem> expireProposals();

  /** 为过期恢复的终态任务追加带上下文占用的会话事件。 */
  void appendRecoveryEvent(
      String ownerId,
      String taskId,
      TaskView view,
      ConversationEventKind eventKind,
      String blocker,
      ConversationContextUsage contextUsage);

  /** 读取指定任务目标修订已声明的交付要求。 */
  List<DeliveryRequirement> deliveryRequirements(String ownerId, String taskId, long goalRevision);

  /** 读取指定任务目标修订已落库的逐项交付记录。 */
  List<DeliveryItem> deliveries(String ownerId, String taskId, long goalRevision);

  /** 在当前有效租约围栏内保存交付要求与逐项交付进度。 */
  void saveDeliveries(
      RunLease lease, List<DeliveryRequirement> requirements, List<DeliveryItem> items);

  /** 仅写入指定修订的初始待办交付清单。 */
  void saveInitialDeliveries(
      String ownerId, String taskId, long goalRevision, List<DeliveryRequirement> requirements);

  /** 幂等记录按需激活的技能名称。 */
  default void recordActivatedSkill(RunLease lease, String skillName) {}
}
