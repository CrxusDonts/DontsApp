package com.donts.backend.agent.infrastructure.engine.approval;

import com.donts.backend.agent.application.approval.dto.DocumentEditContent;
import com.donts.backend.agent.application.approval.dto.OperationReceipt;
import com.donts.backend.agent.application.approval.dto.ProposalContent;
import com.donts.backend.agent.application.approval.dto.ProposalKind;
import com.donts.backend.agent.application.approval.dto.ProposalResolution;
import com.donts.backend.agent.application.approval.dto.ProposalStatus;
import com.donts.backend.agent.application.approval.dto.UserInputContent;
import com.donts.backend.agent.application.approval.dto.UserInputProtocol;
import com.donts.backend.agent.application.approval.dto.UserInputResponse;
import com.donts.backend.agent.application.approval.port.ApprovalStore;
import com.donts.backend.agent.application.content.dto.DocumentEditSummary;
import com.donts.backend.agent.application.conversation.cloud.MaterialCitationCanonicalizer;
import com.donts.backend.agent.application.conversation.cloud.port.ConversationStore;
import com.donts.backend.agent.application.conversation.dto.WorkRefSummary;
import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.domain.task.model.CaptureRef;
import com.donts.backend.agent.domain.task.model.DocumentRef;
import com.donts.backend.agent.domain.task.model.WorkRef;
import com.donts.backend.agent.infrastructure.engine.checkpoint.ApprovalRequiredException;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.message.ContentBlock;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolResultState;
import io.agentscope.core.message.ToolUseBlock;
import java.time.Instant;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.function.Function;
import java.util.stream.Collectors;
import lombok.RequiredArgsConstructor;
import org.apache.commons.lang3.StringUtils;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.stereotype.Component;

/**
 * 统一单跳恢复器：仅处理 {@code ToolSuspendException} 产生的挂起工具断点，
 * 按 {@code callId} 将本目标修订已决的 {@link ProposalResolution} 注入为 {@link MsgRole#TOOL} 回执。
 */
@Component
@RequiredArgsConstructor
public class ApprovalResumption {
  /** 决断结果中的稳定状态键。 */
  private static final String STATUS = "status";

  /** 读取审批状态；只处理当前目标修订对应的决定。 */
  private final ApprovalStore approvals;

  /** 可选注入的会话引用存储端口，用于在审批通过恢复时同步登记并返回 {@code d<n>}/{@code c<n>} 短句柄。 */
  private final ObjectProvider<ConversationStore> conversations;

  /** 用户在框架挂起前可能已经做出决定。整批仍有待审操作时，返回第一条等待中的提案。 */
  public Optional<EngineRunResult.PausedForDecision> pending(
      RunLease lease, List<ToolUseBlock> calls) {
    return calls.stream()
        .map(
            call ->
                approvals.byCall(
                    lease.ownerId(), lease.taskId(), lease.goalRevision(), call.getId()))
        .flatMap(Optional::stream)
        .filter(
            item ->
                ProposalStatus.findByCode(item.status())
                    .map(ProposalStatus::isUnresolved)
                    .orElse(false))
        .findFirst()
        .map(item -> new EngineRunResult.PausedForDecision(item.id(), item.kind(), item.summary()));
  }

  /** 将当前租约内已经持久化的审批结果逐项映射到原调用号。 */
  public List<ContentBlock> resolve(RunLease lease, List<ToolUseBlock> pending) {
    Map<String, ProposalResolution> resolutions =
        approvals.resolutions(lease, pending.stream().map(ToolUseBlock::getId).toList()).stream()
            .filter(r -> r.goalRevision() == lease.goalRevision())
            .collect(Collectors.toMap(ProposalResolution::callId, Function.identity()));
    List<ContentBlock> blocks = new ArrayList<>(pending.size());
    for (ToolUseBlock call : pending) {
      blocks.add(resultBlock(lease, call, resolutions.get(call.getId())));
    }
    return blocks;
  }

  private ContentBlock resultBlock(
      RunLease lease, ToolUseBlock call, ProposalResolution resolution) {
    if (resolution == null) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    ProposalStatus status =
        ProposalStatus.findByCode(resolution.status())
            .orElseThrow(() -> new BusinessException(ErrorCode.OPERATION_CONFLICT));
    OperationReceipt receipt = resolution.receipt();
    if (status.getState().requiresVerification(receipt != null)) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    if (status.isUnresolved()) {
      throw new ApprovalRequiredException();
    }
    if (AgentToolNames.ASK_USER.equals(call.getName())
        || (receipt != null && ProposalKind.USER_INPUT.getCode().equals(receipt.action()))) {
      return userInputResultBlock(lease, call, resolution);
    }
    if (isMcpAccessCall(call, resolution)) {
      return mcpAccessResultBlock(call, status, resolution);
    }
    Map<String, Object> body = new LinkedHashMap<>();
    body.put(STATUS, status.getCode());
    if (status == ProposalStatus.APPLIED) {
      appendSavedObject(body, lease, call, resolution);
    }
    if (receipt != null) {
      body.put("receipt", receipt);
    }
    return ToolResultBlock.text(JsonUtils.toJson(body))
        .withState(ToolResultState.SUCCESS)
        .withIdAndName(call.getId(), call.getName());
  }

  private void appendSavedObject(
      Map<String, Object> body, RunLease lease, ToolUseBlock call, ProposalResolution resolution) {
    OperationReceipt receipt = resolution.receipt();
    if (StringUtils.isBlank(receipt.targetId())) {
      return;
    }
    long revision = Math.max(0L, receipt.revision());
    String action = receipt.action();
    WorkRef ref;
    boolean edited = ProposalKind.DOCUMENT_EDIT.getCode().equals(action);
    if (edited || ProposalKind.DOCUMENT_CREATE.getCode().equals(action)) {
      ref = new DocumentRef(receipt.targetId(), revision);
      body.put("approvalHistory", documentApprovalHistory(resolution));
      if (edited && AgentToolNames.EDIT_DOC.equals(call.getName())) {
        DocumentEditSummary edit = savedEdit(lease, resolution);
        if (edit != null) {
          body.put("edit", edit);
        }
      }
    } else if (ProposalKind.CAPTURE_NOTE.getCode().equals(action)) {
      // 收集还可能使用设备授权，不能从未标记自动批准推断为手动确认。
      ref = new CaptureRef(receipt.targetId(), revision);
    } else {
      return;
    }
    String handle = registerReceiptHandle(lease, call, receipt, ref);
    if (StringUtils.isNotBlank(handle)) {
      body.put("handle", handle);
      body.put("refLink", MaterialCitationCanonicalizer.REF_SCHEME + handle);
    }
  }

  /**
   * 恢复工具调用时向模型提供的文档审批记录。
   *
   * @param status 提案所处的审批阶段
   * @param at 该阶段在提案表中的记录时间
   */
  private record ApprovalStep(String status, Instant at) {}

  /** 工具在待审时挂起，模型恢复时只能收到一次最终结果。 */
  private static List<ApprovalStep> documentApprovalHistory(ProposalResolution resolution) {
    if (resolution.autoApproved()) {
      return List.of(new ApprovalStep("auto_approved", resolution.updatedAt()));
    }
    return List.of(
        new ApprovalStep("waiting_confirmation", resolution.createdAt()),
        new ApprovalStep("user_confirmed", resolution.updatedAt()));
  }

  /** 只核对本次恢复的已生效编辑。提案原文不可用时保留正式回执，避免重试已完成的写入。 */
  private DocumentEditSummary savedEdit(RunLease lease, ProposalResolution resolution) {
    try {
      ProposalContent content = approvals.readContent(lease.ownerId(), resolution.proposalId());
      if (content instanceof DocumentEditContent edit
          && edit.documentId().equals(resolution.receipt().targetId())) {
        return DocumentEditSummary.verified(edit.payload().prepared(), resolution.receipt());
      }
    } catch (BusinessException unavailable) {
      // 原文可能存放在暂不可用的附件服务中。仅省略补充的片段。
      return null;
    }
    return null;
  }

  private String registerReceiptHandle(
      RunLease lease, ToolUseBlock call, OperationReceipt receipt, WorkRef ref) {
    ConversationStore convStore = conversations == null ? null : conversations.getIfAvailable();
    if (convStore == null || StringUtils.isAnyBlank(lease.ownerId(), lease.conversationId())) {
      return null;
    }
    Optional<String> existing =
        convStore.findReferenceHandle(
            lease.ownerId(), lease.conversationId(), ref.refType(), ref.objectKey());
    if (existing.isPresent() && StringUtils.isNotBlank(existing.get())) {
      return existing.get();
    }
    String title = extractInputTitle(call, receipt.targetId());
    long revision = receipt.revision();
    WorkRefSummary summary =
        WorkRefSummary.builder()
            .ref(ref)
            .title(title)
            .versionLabel(revision > 0 ? "r" + revision : null)
            .sourceTaskId(lease.taskId())
            .goalRevision(lease.goalRevision())
            .touchedAt(Instant.now())
            .build();
    convStore.upsertReference(lease.ownerId(), lease.conversationId(), summary);
    return convStore
        .findReferenceHandle(
            lease.ownerId(), lease.conversationId(), ref.refType(), ref.objectKey())
        .orElse(null);
  }

  private static String extractInputTitle(ToolUseBlock call, String fallback) {
    if (call != null
        && call.getInput() != null
        && call.getInput().get("title") instanceof String rawTitle
        && StringUtils.isNotBlank(rawTitle)) {
      return rawTitle.strip();
    }
    return fallback;
  }

  private static boolean isMcpAccessCall(ToolUseBlock call, ProposalResolution resolution) {
    if (resolution.receipt() != null
        && ProposalKind.MCP_ACCESS.getCode().equals(resolution.receipt().action())) {
      return true;
    }
    return AgentToolNames.MCP_CALL.equals(call.getName())
        && call.getInput() != null
        && "request_access".equals(call.getInput().get("mode"));
  }

  private ContentBlock mcpAccessResultBlock(
      ToolUseBlock call, ProposalStatus status, ProposalResolution resolution) {
    Map<String, Object> result;
    if (status != ProposalStatus.APPLIED) {
      result = Map.of(STATUS, status.getCode());
    } else if (resolution.response() == null) {
      result = Map.of(STATUS, "authorization_unavailable");
    } else {
      Object approvedScope = JsonUtils.fromJson(resolution.response(), Object.class);
      // 恢复的是访问范围。明确指出尚未执行外部操作，不能把提案状态当作查询或写入回执。
      result =
          Map.of(
              STATUS,
              status.getCode(),
              "scope",
              approvedScope,
              "hint",
              "已授予访问范围，尚未查询或写入。若原任务要求查询，请用 tool_search 按目标和 scope.connectionId 查找只读工具，"
                  + "按返回的工具名和参数定义调用 mcp_call(mode=query)，以真实查询结果回答。授权本身不允许写入。");
    }
    return ToolResultBlock.text(JsonUtils.toJson(result))
        .withState(ToolResultState.SUCCESS)
        .withIdAndName(call.getId(), call.getName());
  }

  private ContentBlock userInputResultBlock(
      RunLease lease, ToolUseBlock call, ProposalResolution resolution) {
    if (resolution.receipt() == null || resolution.response() == null) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    UserInputContent content =
        JsonUtils.fromJson(
            approvals.body(lease.ownerId(), resolution.receipt().targetId()),
            UserInputContent.class);
    UserInputResponse response = JsonUtils.fromJson(resolution.response(), UserInputResponse.class);
    String resultJson = UserInputProtocol.formatToolResult(content, response);
    return ToolResultBlock.text(resultJson)
        .withState(ToolResultState.SUCCESS)
        .withIdAndName(call.getId(), call.getName());
  }
}
