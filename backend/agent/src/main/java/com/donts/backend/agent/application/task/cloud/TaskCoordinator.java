package com.donts.backend.agent.application.task.cloud;

import com.donts.backend.agent.application.task.cloud.dto.EnqueueTaskCommand;
import com.donts.backend.agent.application.task.cloud.dto.QueueAction;
import com.donts.backend.agent.application.task.cloud.dto.TaskAdmissionQuery;
import com.donts.backend.agent.application.task.cloud.dto.TaskRunBinding;
import com.donts.backend.agent.application.task.cloud.dto.TaskView;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.cloud.model.DeliveryAssessment;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import java.util.List;
import java.util.Optional;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

/**
 * 任务准入、控制动作与执行生命周期应用层统一协调门面（集中管理跨存储编排，避免持久化层产生循环依赖或绕过应用层事件）。
 */
@Service
@RequiredArgsConstructor
public class TaskCoordinator {
  /** 任务准入编排器。 */
  private final TaskAdmissionOrchestrator admission;

  /** 任务控制状态迁移编排器。 */
  private final TaskControlOrchestrator control;

  /** 任务领取、运行上下文装配与终结结算编排器。 */
  private final TaskLeaseOrchestrator lease;

  public Optional<TaskView> admitted(TaskAdmissionQuery query) {
    return admission.admitted(query);
  }

  public boolean atConversationLimit(String ownerId, String conversationId) {
    return admission.atConversationLimit(ownerId, conversationId);
  }

  public TaskView enqueue(EnqueueTaskCommand command) {
    return admission.enqueue(command);
  }

  public Optional<TaskView> findView(String ownerId, String taskId) {
    return control.findView(ownerId, taskId);
  }

  public List<TaskView> listViews(String ownerId, String conversationId) {
    return control.listViews(ownerId, conversationId);
  }

  public void restrictToReadOnly(String ownerId, String taskId, long goalRevision) {
    control.restrictToReadOnly(ownerId, taskId, goalRevision);
  }

  public TaskView steer(
      SessionReference session,
      String taskId,
      String operationId,
      long expectedRevision,
      String instruction) {
    return control.steer(session, taskId, operationId, expectedRevision, instruction);
  }

  public TaskView editQueued(
      SessionReference session,
      String taskId,
      String operationId,
      long expectedRevision,
      String newGoal) {
    return control.editQueued(session, taskId, operationId, expectedRevision, newGoal);
  }

  public TaskView queueAction(SessionReference session, String taskId, QueueAction action) {
    return control.queueAction(session, taskId, action);
  }

  public TaskView resume(
      SessionReference session, String taskId, String operationId, long expectedRevision) {
    return control.resume(session, taskId, operationId, expectedRevision);
  }

  public TaskView cancel(String ownerId, String taskId) {
    return control.cancel(ownerId, taskId);
  }

  public Optional<RunLease> bindRun(TaskRunBinding binding) {
    return lease.bindRun(binding);
  }

  public RunInput loadRunInput(RunLease runLease) {
    return lease.loadRunInput(runLease);
  }

  public void finish(RunLease runLease, DeliveryAssessment assessment, String forcedBlocker) {
    lease.finish(runLease, assessment, forcedBlocker);
  }

  public void expireProposals() {
    lease.expireProposals();
  }
}
