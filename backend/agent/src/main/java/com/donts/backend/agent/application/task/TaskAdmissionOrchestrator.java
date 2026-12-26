package com.donts.backend.agent.application.task;

import com.donts.backend.agent.application.capability.port.TaskCapabilityAdmission;
import com.donts.backend.agent.application.conversation.dto.ConversationContextUsage;
import com.donts.backend.agent.application.conversation.port.ConversationContextUsageResolver;
import com.donts.backend.agent.application.mcp.port.McpConnectionStore;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelView;
import com.donts.backend.agent.application.model.port.SessionModelAdmission;
import com.donts.backend.agent.application.sandbox.dto.ExecutionInputs;
import com.donts.backend.agent.application.sandbox.port.SandboxStore;
import com.donts.backend.agent.application.sandbox.port.SandboxTemplateResolver;
import com.donts.backend.agent.application.serviceconfig.dto.ToolServiceProvider;
import com.donts.backend.agent.application.serviceconfig.port.ToolServiceConnections;
import com.donts.backend.agent.application.task.dto.EnqueueTaskCommand;
import com.donts.backend.agent.application.task.dto.TaskAdmissionQuery;
import com.donts.backend.agent.application.task.dto.TaskAdmissionRecord;
import com.donts.backend.agent.application.task.dto.TaskQueueWakeRequestedEvent;
import com.donts.backend.agent.application.task.dto.TaskView;
import com.donts.backend.agent.application.task.policy.port.ExecutionPolicyAccess;
import com.donts.backend.agent.application.task.port.TaskStore;
import com.donts.backend.agent.domain.task.model.ApprovalMode;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import java.util.List;
import java.util.Objects;
import java.util.Optional;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

/**
 * 任务准入幂等校验、新任务入库与跨存储全量依赖快照冻结应用编排器。
 */
@Component
@RequiredArgsConstructor
public class TaskAdmissionOrchestrator {
  /** 任务纯持久化端口。 */
  private final TaskStore tasks;

  /** MCP 连接授权冻结存储端口。 */
  private final McpConnectionStore connections;

  /** 工具服务配置冻结端口。 */
  private final ToolServiceConnections toolServices;

  /** 沙箱准入选项存储端口。 */
  private final SandboxStore sandboxes;

  /** 沙箱模板准入解析端口。 */
  private final SandboxTemplateResolver sandboxAdmissions;

  /** 任务能力快照冻结端口。 */
  private final TaskCapabilityAdmission capabilityAdmission;

  /** 预算周期执行策略存储端口。 */
  private final ExecutionPolicyAccess executionPolicies;

  /** 会话模型选择准入与修订校验端口。 */
  private final SessionModelAdmission modelSelections;

  /** 可选注入的实时会话上下文占用解析端口。 */
  private final ObjectProvider<ConversationContextUsageResolver> contextUsageResolver;

  /** 提交后发布队列唤醒事件的应用事件发布器。 */
  private final ApplicationEventPublisher eventPublisher;

  @Transactional(readOnly = true)
  public Optional<TaskView> admitted(TaskAdmissionQuery query) {
    if (query == null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    Optional<TaskAdmissionRecord> found =
        tasks.findAdmission(query.ownerId(), query.conversationId(), query.operationId());
    if (found.isEmpty()) {
      return Optional.empty();
    }
    TaskAdmissionRecord existing = found.get();
    String taskId = existing.view().id();
    List<String> requestedSkills = query.skillIds().stream().distinct().sorted().toList();
    List<String> existingSkills = capabilityAdmission.pinnedSkillIds(query.ownerId(), taskId);
    if (!sandboxes.options(query.ownerId(), taskId).equals(query.executionInputs())
        || !existing.originalGoal().equals(query.goal())
        || !Objects.equals(existing.expectedSelectionRevision(), query.expectedSelectionRevision())
        || !Objects.equals(existing.expectedApprovalMode(), query.expectedApprovalMode())
        || !Objects.equals(existing.workflowDigest(), query.workflowDigest())
        || !existingSkills.equals(requestedSkills)
        || !Objects.equals(existing.view().parentTaskId(), query.parentTaskId())
        || !Objects.equals(existing.view().reworkOfTaskId(), query.reworkOfTaskId())
        || !existing.contextIds().equals(query.contextIds())) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    return Optional.of(existing.view());
  }

  public boolean atConversationLimit(String ownerId, String conversationId) {
    return tasks.atConversationLimit(ownerId, conversationId);
  }

  @Transactional
  public TaskView enqueue(EnqueueTaskCommand command) {
    if (command == null || command.session() == null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    SessionReference session = command.session();
    tasks.lockConversation(session.ownerId(), command.conversationId());
    List<String> contextIds =
        command.contextMaterials().stream()
            .map(material -> material.metadata().sourceId())
            .sorted()
            .toList();
    TaskAdmissionQuery admissionQuery =
        TaskAdmissionQuery.builder()
            .ownerId(session.ownerId())
            .conversationId(command.conversationId())
            .operationId(command.operationId())
            .goal(command.goal())
            .contextIds(contextIds)
            .executionInputs(command.executionInputs())
            .expectedSelectionRevision(command.expectedSelectionRevision())
            .expectedApprovalMode(command.expectedApprovalMode())
            .workflowDigest(command.workflow() == null ? null : command.workflow().digest())
            .skillIds(command.skillIds())
            .parentTaskId(command.parentTaskId())
            .reworkOfTaskId(command.reworkOfTaskId())
            .build();
    Optional<TaskView> duplicate = admitted(admissionQuery);
    if (duplicate.isPresent()) {
      return duplicate.get();
    }

    ApprovalMode approvalMode =
        tasks.conversationApprovalMode(session.ownerId(), command.conversationId());
    if (command.expectedApprovalMode() != null
        && !approvalMode.getCode().equals(command.expectedApprovalMode())) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    modelSelections.requireSelectionRevision(
        session.ownerId(), command.conversationId(), command.expectedSelectionRevision());
    ModelView model = modelSelections.admitForSession(session, command.conversationId());
    if (!model.available()) {
      throw new BusinessException(ErrorCode.AGENT_MODEL_UNAVAILABLE);
    }
    if (tasks.atConversationLimit(session.ownerId(), command.conversationId())) {
      throw new BusinessException(ErrorCode.PAYLOAD_TOO_LARGE);
    }

    String taskId = tasks.insertAdmittedTask(command, model, contextIds);
    freezeTaskDependencies(command, taskId, model, approvalMode);
    // 执行策略和输入附件随依赖冻结写入，首个事件与准入响应应共享冻结后的投影。
    TaskView view = tasks.findView(session.ownerId(), taskId).orElseThrow();
    ConversationContextUsage contextUsage =
        command.replacingTask()
            ? TerminalContextUsageSupport.resolve(
                tasks, contextUsageResolver, session.ownerId(), command.conversationId(), view)
            : null;
    tasks.finalizeAdmittedTask(session.ownerId(), taskId, view, contextUsage);
    if (eventPublisher != null) {
      eventPublisher.publishEvent(new TaskQueueWakeRequestedEvent());
    }
    return view;
  }

  private void freezeTaskDependencies(
      EnqueueTaskCommand command, String taskId, ModelView model, ApprovalMode approvalMode) {
    SessionReference session = command.session();
    ExecutionInputs options = command.executionInputs();
    ModelExecutionOptions initialOptions =
        modelSelections.initialOptions(session.ownerId(), command.conversationId());
    executionPolicies.forNewEpoch(session.ownerId(), taskId, 1, model, initialOptions);
    toolServices.freeze(session.ownerId(), taskId, ToolServiceProvider.E2B);
    toolServices.freeze(session.ownerId(), taskId, ToolServiceProvider.TAVILY);
    String template = sandboxAdmissions.template(session.ownerId(), taskId, options);
    sandboxes.admit(session.ownerId(), taskId, options, template);
    if (command.scheduleTrigger() == null) {
      connections.freeze(session.ownerId(), taskId, session.digest());
    }
    capabilityAdmission.freeze(
        session,
        taskId,
        options,
        template,
        command.skillIds(),
        command.inputOutputs(),
        command.documentDraft(),
        command.scheduleTrigger() != null,
        approvalMode);
  }
}
