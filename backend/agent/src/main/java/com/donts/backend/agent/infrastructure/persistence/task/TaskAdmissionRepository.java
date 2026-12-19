package com.donts.backend.agent.infrastructure.persistence.task;

import com.donts.backend.agent.application.conversation.dto.ConversationContextUsage;
import com.donts.backend.agent.application.conversation.dto.ConversationEventKind;
import com.donts.backend.agent.application.conversation.dto.EventPayload;
import com.donts.backend.agent.application.material.dto.MaterialCard;
import com.donts.backend.agent.application.material.dto.MaterialContent;
import com.donts.backend.agent.application.model.dto.ModelView;
import com.donts.backend.agent.application.schedule.dto.ScheduleTrigger;
import com.donts.backend.agent.application.task.dto.DocumentWorkflowSource;
import com.donts.backend.agent.application.task.dto.EnqueueTaskCommand;
import com.donts.backend.agent.application.task.dto.TaskAdmissionRecord;
import com.donts.backend.agent.application.task.dto.TaskView;
import com.donts.backend.agent.domain.conversation.service.ConversationTitleFormatter;
import com.donts.backend.agent.domain.task.model.ApprovalMode;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.domain.task.service.ResearchPolicy;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationEvents;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationMapper;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationMessageRow;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationReferenceRegistrar;
import com.donts.backend.agent.infrastructure.persistence.material.TaskMaterialMapper;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import java.util.Arrays;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 任务准入幂等记录读取与新任务行纯持久化协作者。 */
@Component
@RequiredArgsConstructor
class TaskAdmissionRepository {
  /** 单会话最大未替换任务数上限。 */
  private static final int MAX_TASKS_PER_CONVERSATION = 100;

  /** 单会话总任务行硬上限（含已替换历史任务），防止反复替换刷表。 */
  private static final int MAX_TOTAL_TASKS_PER_CONVERSATION = 300;

  /** 任务、运行与交付专属 Mapper。 */
  private final TaskMapper tasks;

  /** 会话行锁、消息绑定与引用索引 Mapper。 */
  private final ConversationMapper conversations;

  /** 准入冻结初始材料写入 Mapper。 */
  private final TaskMaterialMapper materials;

  /** 同事务会话事件追加器。 */
  private final ConversationEvents events;

  /** 任务交付存储协作者。 */
  private final TaskDeliveryStore deliveryStore;

  /** 任务状态控制协作者。 */
  private final TaskControlRepository control;

  Optional<TaskAdmissionRecord> findAdmission(
      String ownerId, String conversationId, String operationId) {
    control.requireConversationExists(ownerId, conversationId);
    TaskRow row = tasks.duplicate(conversationId, operationId);
    if (row == null) {
      return Optional.empty();
    }
    DocumentWorkflowSource existingWorkflow = row.workflowSource();
    String existingWorkflowDigest = existingWorkflow == null ? null : existingWorkflow.digest();
    List<String> existingContexts =
        Arrays.asList(JsonUtils.fromJson(row.getContextIds(), String[].class));
    TaskAdmissionRecord record =
        TaskAdmissionRecord.builder()
            .view(control.resolveView(row))
            .originalGoal(row.getOriginalGoal())
            .expectedSelectionRevision(row.getExpectedSelectionRevision())
            .expectedApprovalMode(row.getExpectedApprovalMode())
            .workflowDigest(existingWorkflowDigest)
            .contextIds(existingContexts)
            .build();
    return Optional.of(record);
  }

  ApprovalMode conversationApprovalMode(String ownerId, String conversationId) {
    return ApprovalMode.fromCodeOrDefault(conversations.approvalMode(ownerId, conversationId));
  }

  boolean atConversationLimit(String ownerId, String conversationId) {
    return tasks.taskCount(ownerId, conversationId) >= MAX_TASKS_PER_CONVERSATION
        || tasks.totalTaskCount(ownerId, conversationId) >= MAX_TOTAL_TASKS_PER_CONVERSATION;
  }

  TaskView insertAdmittedTask(
      EnqueueTaskCommand command, ModelView model, List<String> contextIds) {
    SessionReference session = command.session();
    TaskRow row = buildNewTaskRow(command, model, contextIds);
    tasks.insertTask(row);
    ScheduleTrigger trigger = command.scheduleTrigger();
    if (trigger != null) {
      tasks.insertOccurrence(trigger.scheduleId(), trigger.scheduledFor(), row.getId());
    }
    tasks.expectedSelectionRevision(
        session.ownerId(), row.getId(), command.expectedSelectionRevision());
    if (command.expectedApprovalMode() != null) {
      tasks.expectedApprovalMode(session.ownerId(), row.getId(), command.expectedApprovalMode());
    }
    persistInitialMaterials(
        session.ownerId(), command.conversationId(), row.getId(), command.contextMaterials());
    deliveryStore.initialize(
        session.ownerId(), row.getId(), 1L, command.executionInputs(), command.initialDeliveries());
    if (command.triggerMessageId() != null && !command.triggerMessageId().isBlank()) {
      int linked =
          conversations.linkMessageTask(
              session.ownerId(), command.conversationId(), command.triggerMessageId(), row.getId());
      if (linked != 1) {
        throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
      }
    }
    control.upsertTaskReference(
        session.ownerId(),
        command.conversationId(),
        row.getId(),
        1L,
        command.goal(),
        TaskStatus.QUEUED.getCode());
    conversations.updateTitle(
        command.conversationId(), ConversationTitleFormatter.placeholder(command.goal()));
    TaskRow saved = control.requireTask(session.ownerId(), row.getId());
    return control.resolveView(saved);
  }

  void finalizeAdmittedTask(
      String ownerId, String taskId, TaskView view, ConversationContextUsage contextUsage) {
    TaskRow saved = control.requireTask(ownerId, taskId);
    EventPayload payload = EventPayload.builder().task(view).contextUsage(contextUsage).build();
    events.append(saved, ConversationEventKind.TASK, payload);
  }

  private TaskRow buildNewTaskRow(
      EnqueueTaskCommand command, ModelView model, List<String> contextIds) {
    TaskRow row = new TaskRow();
    String id =
        command.taskId() == null || command.taskId().isBlank()
            ? UUID.randomUUID().toString()
            : command.taskId().strip();
    row.setId(id);
    row.setConversationId(command.conversationId());
    row.setOwnerId(command.session().ownerId());
    row.setOperationId(command.operationId());
    row.setSessionDigest(command.session().digest());
    row.setGoal(command.goal());
    row.setContextIds(JsonUtils.toJson(contextIds));
    row.setModelId(model.id());
    row.setModelVersion(model.version());
    if (command.workflow() != null) {
      row.setWorkflowInput(JsonUtils.toJson(command.workflow()));
    }
    row.setTriggerMessageId(command.triggerMessageId());
    row.setParentTaskId(command.parentTaskId());
    if (command.sourceRef() != null) {
      row.setSourceRefJson(JsonUtils.toJson(command.sourceRef()));
    }
    row.setReworkOfTaskId(command.reworkOfTaskId());
    row.setQueueTextOnly(isQueueTextOnly(command));
    return row;
  }

  private boolean isQueueTextOnly(EnqueueTaskCommand command) {
    if (command.workflow() != null
        || command.parentTaskId() != null
        || command.sourceRef() != null
        || command.reworkOfTaskId() != null
        || command.documentDraft() != null
        || !command.contextMaterials().isEmpty()
        || command.executionInputs().constrained()
        || !command.executionInputs().inputAssetIds().isEmpty()
        || !command.inputOutputs().isEmpty()
        || !command.skillIds().isEmpty()
        || !command.initialDeliveries().isEmpty()) {
      return false;
    }
    if (command.triggerMessageId() == null) {
      return true;
    }
    ConversationMessageRow trigger =
        conversations.findMessageById(
            command.session().ownerId(), command.conversationId(), command.triggerMessageId());
    return trigger != null && trigger.view().references().isEmpty();
  }

  private void persistInitialMaterials(
      String ownerId,
      String conversationId,
      String taskId,
      List<MaterialContent> contextMaterials) {
    long totalBytes =
        contextMaterials.stream().mapToLong(material -> material.metadata().byteSize()).sum();
    ResearchPolicy.materialBudget(contextMaterials.size(), totalBytes);
    ConversationReferenceRegistrar referenceRegistrar =
        new ConversationReferenceRegistrar(conversations);
    for (MaterialContent material : contextMaterials) {
      MaterialCard card = material.metadata().card();
      String cardJson = card == null ? null : JsonUtils.toJson(card);
      materials.insertMaterial(taskId, ownerId, material, cardJson);
      referenceRegistrar.registerMaterialReference(
          ownerId, conversationId, taskId, material.metadata(), null);
    }
  }
}
