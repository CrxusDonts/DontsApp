package com.donts.backend.agent;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.approval.ProposalDecisions;
import com.donts.backend.agent.application.approval.dto.AutoApplyDocumentResult;
import com.donts.backend.agent.application.approval.dto.CaptureNoteContent;
import com.donts.backend.agent.application.approval.dto.CreateProposalContent;
import com.donts.backend.agent.application.approval.dto.DocumentCreateContent;
import com.donts.backend.agent.application.approval.dto.DocumentEditContent;
import com.donts.backend.agent.application.approval.dto.EditProposalContent;
import com.donts.backend.agent.application.approval.dto.OperationReceipt;
import com.donts.backend.agent.application.approval.dto.ProposalKind;
import com.donts.backend.agent.application.approval.dto.ProposalStatus;
import com.donts.backend.agent.application.approval.dto.ProposalSummary;
import com.donts.backend.agent.application.approval.port.ApprovalStore;
import com.donts.backend.agent.application.capture.port.CaptureGrantStore;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationEventKind;
import com.donts.backend.agent.application.execution.dto.ExecutionItem;
import com.donts.backend.agent.application.execution.dto.ExecutionItemDetail;
import com.donts.backend.agent.application.mcp.cloud.port.ExternalActionStore;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.domain.task.model.ApprovalMode;
import com.donts.backend.agent.infrastructure.engine.approval.ApprovalResumption;
import com.donts.backend.agent.infrastructure.engine.prompt.AgentPrompt;
import com.donts.backend.agent.infrastructure.engine.prompt.AgentPromptComposer;
import com.donts.backend.agent.infrastructure.persistence.execution.ExecutionHistoryMapper;
import com.donts.backend.agent.infrastructure.persistence.execution.ExecutionItemRow;
import com.donts.backend.capture.api.CaptureAgentApi;
import com.donts.backend.capture.api.CaptureAgentApi.Note;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.identity.api.ExecutionIdentity;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import com.donts.backend.knowledge.api.KnowledgeApi;
import com.donts.backend.knowledge.api.KnowledgeApi.DocumentSnapshot;
import com.donts.backend.knowledge.api.KnowledgeEditApi;
import com.donts.backend.knowledge.api.KnowledgeEditApi.EditReceipt;
import com.donts.backend.knowledge.api.KnowledgeEditApi.PreparedEdit;
import com.donts.backend.knowledge.api.edit.ContentEditPlan;
import com.donts.backend.knowledge.api.edit.ContentEditPreview;
import com.donts.testing.agent.PromptFixtures;
import io.agentscope.core.message.ToolUseBlock;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.function.Supplier;
import org.junit.jupiter.api.Test;

class BypassApprovalTest {
  private static final RunLease LEASE =
      RunLease.builder()
          .runId("run-1")
          .taskId("task-1")
          .conversationId("conv-1")
          .ownerId("owner-1")
          .sessionDigest("sess-1")
          .fencing(1L)
          .goalRevision(1L)
          .build();

  private static TaskFence directFence() {
    return new TaskFence() {
      @Override
      public <T> T fenced(RunLease lease, Supplier<T> action) {
        return action.get();
      }

      @Override
      public void assertActive(RunLease lease) {}
    };
  }

  private static ProposalSummary proposalSummary(String id, String kind, long baseRevision) {
    return ProposalSummary.builder()
        .id(id)
        .taskId(LEASE.taskId())
        .kind(kind)
        .targetId("target-" + id)
        .baseRevision(baseRevision)
        .goalRevision(LEASE.goalRevision())
        .summary("摘要 " + id)
        .digest("digest-" + id)
        .status(ProposalStatus.PENDING.getCode())
        .expiresAt(Instant.now().plusSeconds(300))
        .build();
  }

  @Test
  void autoApplyDocumentHandlesCreateEditAndRevisionConflictWithoutBlockingTask() {
    var approvals = mock(ApprovalStore.class);
    var external = mock(ExternalActionStore.class);
    var knowledge = mock(KnowledgeApi.class);
    var edits = mock(KnowledgeEditApi.class);
    var captures = mock(CaptureAgentApi.class);
    var captureGrants = mock(CaptureGrantStore.class);
    var identity = mock(ExecutionIdentity.class);
    when(identity.isActive(new SessionReference("owner-1", "sess-1"))).thenReturn(true);

    ProposalDecisions decisions =
        new ProposalDecisions(
            approvals,
            external,
            knowledge,
            edits,
            captures,
            captureGrants,
            identity,
            directFence());

    // 1. 新建文档自动应用
    ProposalSummary createSummary =
        proposalSummary("prop-create", ProposalKind.DOCUMENT_CREATE.getCode(), 0L);
    String opCreate = UUID.randomUUID().toString();
    CreateProposalContent createPayload = new CreateProposalContent(opCreate, "新文章", "# 新文章");
    var emptyDoc = createPayload.content();
    when(approvals.inspect("owner-1", "prop-create")).thenReturn(createSummary);
    when(approvals.readContent("owner-1", "prop-create"))
        .thenReturn(new DocumentCreateContent(createPayload));
    when(knowledge.createDocument("owner-1", opCreate, "新文章", emptyDoc, null, null))
        .thenReturn(
            new DocumentSnapshot("doc-created", "新文章", emptyDoc, 1L, Instant.now(), List.of()));

    assertThat(decisions.autoApplyDocument(LEASE, "prop-create"))
        .isEqualTo(AutoApplyDocumentResult.APPLIED);
    verify(approvals).markAutoApplied(eq("prop-create"), any(OperationReceipt.class));
    verify(approvals).appendTaskEvent("owner-1", "task-1", ConversationEventKind.APPROVAL);

    // 2. 编辑文档自动应用（匹配 baseRevision）
    ProposalSummary editSummary =
        proposalSummary("prop-edit", ProposalKind.DOCUMENT_EDIT.getCode(), 2L);
    PreparedEdit prepared = mock(PreparedEdit.class);
    ContentEditPreview preview = mock(ContentEditPreview.class);
    when(prepared.preview()).thenReturn(preview);
    when(preview.digest()).thenReturn("preview-digest");
    when(preview.changedBlockIds()).thenReturn(List.of("b1"));
    ContentEditPlan plan = mock(ContentEditPlan.class);
    DocumentEditContent editContent =
        new DocumentEditContent("doc-1", new EditProposalContent(plan, prepared));
    EditReceipt receipt = mock(EditReceipt.class);
    when(receipt.documentId()).thenReturn("doc-1");
    when(receipt.operationId()).thenReturn("op-edit");
    when(receipt.revision()).thenReturn(3L);
    when(receipt.resultHash()).thenReturn("h1");
    when(receipt.changedBlockIds()).thenReturn(List.of("b1"));
    when(approvals.inspect("owner-1", "prop-edit")).thenReturn(editSummary);
    when(approvals.readContent("owner-1", "prop-edit")).thenReturn(editContent);
    when(edits.currentRevision("owner-1", "doc-1", 2L)).thenReturn(true);
    when(edits.commit(eq("owner-1"), eq("doc-1"), any())).thenReturn(receipt);

    assertThat(decisions.autoApplyDocument(LEASE, "prop-edit"))
        .isEqualTo(AutoApplyDocumentResult.APPLIED);
    verify(approvals).markAutoApplied(eq("prop-edit"), any(OperationReceipt.class));

    // 3. 修订冲突仅标记提案 CONFLICTED 并作废挂起提案，不直接调用 blockTask
    ProposalSummary conflictSummary =
        proposalSummary("prop-conflict", ProposalKind.DOCUMENT_EDIT.getCode(), 2L);
    when(approvals.inspect("owner-1", "prop-conflict")).thenReturn(conflictSummary);
    when(approvals.readContent("owner-1", "prop-conflict")).thenReturn(editContent);
    when(edits.currentRevision("owner-1", "doc-1", 2L)).thenReturn(false);

    assertThat(decisions.autoApplyDocument(LEASE, "prop-conflict"))
        .isEqualTo(AutoApplyDocumentResult.CONFLICTED);
    verify(approvals).markResolved("prop-conflict", ProposalStatus.CONFLICTED, null, null);
    verify(approvals).invalidatePending("task-1", ProposalStatus.CANCELLED);
    verify(approvals, never()).blockTask(anyString(), anyString(), anyString(), any());
  }

  @Test
  void autoCaptureInBypassSkipsGrantsAndChecksSession() {
    var approvals = mock(ApprovalStore.class);
    var external = mock(ExternalActionStore.class);
    var knowledge = mock(KnowledgeApi.class);
    var edits = mock(KnowledgeEditApi.class);
    var captures = mock(CaptureAgentApi.class);
    var captureGrants = mock(CaptureGrantStore.class);
    var identity = mock(ExecutionIdentity.class);

    ProposalDecisions decisions =
        new ProposalDecisions(
            approvals,
            external,
            knowledge,
            edits,
            captures,
            captureGrants,
            identity,
            directFence());

    ProposalSummary summary = proposalSummary("prop-cap", ProposalKind.CAPTURE_NOTE.getCode(), 0L);
    when(approvals.inspect("owner-1", "prop-cap")).thenReturn(summary);
    when(approvals.readContent("owner-1", "prop-cap"))
        .thenReturn(new CaptureNoteContent(new Note("灵感", "内容")));
    when(identity.isActive(new SessionReference("owner-1", "sess-1")))
        .thenReturn(true)
        .thenReturn(false);
    when(captures.createNote("owner-1", "prop-cap", new Note("灵感", "内容")))
        .thenReturn(
            new CaptureAgentApi.Snapshot(
                "cap-1", "note", "灵感", 1L, "text", "内容", null, null, null, List.of(), List.of()));

    assertThat(decisions.autoCapture(LEASE, "prop-cap", true)).isTrue();
    verify(captureGrants, never()).lockActive(any());
    verify(approvals).markAutoApplied(eq("prop-cap"), any(OperationReceipt.class));

    assertThatThrownBy(() -> decisions.autoCapture(LEASE, "prop-cap", true))
        .isInstanceOf(BusinessException.class)
        .extracting(e -> ((BusinessException) e).getCode())
        .isEqualTo(ErrorCode.UNAUTHENTICATED);
  }

  @Test
  void executionItemRowProjectsBypassPreviewAndPromptIncludesBypassOnlyWhenEnabled() {
    ExecutionItem base =
        ExecutionItem.builder()
            .id("item-1")
            .taskId("task-1")
            .callId("call-1")
            .kind("tool")
            .name(AgentToolNames.MCP_CALL)
            .status("running")
            .preview("conn-1")
            .revision(1)
            .build();
    ExecutionItemDetail baseDetail = new ExecutionItemDetail(base, "{}", "", false, false);
    String summaryJson = JsonUtils.toJson(base);
    String detailJson = JsonUtils.toJson(baseDetail);

    ExecutionItemRow executingRow =
        new ExecutionItemRow(summaryJson, detailJson, true, "executing", null, true);
    assertThat(executingRow.item().outputPreview()).isEqualTo("已自动批准，执行中（Bypass）");
    assertThat(executingRow.detail().output()).contains("\"autoApproved\":true");

    String receiptJson =
        JsonUtils.toJson(
            OperationReceipt.builder()
                .action("mcp_action")
                .targetId("conn-1")
                .operationId("op-1")
                .revision(1L)
                .resultHash("hash")
                .changedBlockIds(List.of())
                .build());
    ExecutionItemRow appliedRow =
        new ExecutionItemRow(summaryJson, detailJson, false, "applied", receiptJson, true);
    assertThat(appliedRow.item().outputPreview()).isEqualTo("已自动应用（Bypass）");

    for (String proposalTool :
        List.of(
            AgentToolNames.WRITE_DOC,
            AgentToolNames.EDIT_DOC,
            AgentToolNames.CAPTURE,
            AgentToolNames.MCP_CALL,
            AgentToolNames.ASK_USER)) {
      ExecutionItem toolItem = base.toBuilder().name(proposalTool).build();
      ExecutionItemRow pendingRow =
          new ExecutionItemRow(JsonUtils.toJson(toolItem), null, false, "pending", null, false);
      assertThat(pendingRow.item().status()).isEqualTo("waiting_confirmation");
      assertThat(ExecutionHistoryMapper.EXECUTION_FROM).contains("'" + proposalTool + "'");
    }
    assertThat(ExecutionHistoryMapper.EXECUTION_FROM)
        .doesNotContain("apply_document_candidate")
        .doesNotContain("create_capture_note")
        .doesNotContain("prepare_connection_action");
    ExecutionItem readOnlyItem = base.toBuilder().name(AgentToolNames.READ_DOC).build();
    ExecutionItemRow readOnlyRow =
        new ExecutionItemRow(JsonUtils.toJson(readOnlyItem), null, true, "pending", null, false);
    assertThat(readOnlyRow.item().status()).isEqualTo("running");

    CapabilitySnapshot baseCaps =
        PromptFixtures.snapshot(Set.of(), false, false, false).toBuilder()
            .approvalMode(ApprovalMode.DEFAULT)
            .build();
    assertThat(AgentPromptComposer.compose(baseCaps))
        .doesNotContain(AgentPrompt.APPROVAL_BYPASS.text());
    assertThat(
            AgentPromptComposer.compose(
                baseCaps.toBuilder().approvalMode(ApprovalMode.BYPASS).build()))
        .endsWith(AgentPrompt.APPROVAL_BYPASS.text());
  }

  @Test
  void resolvedWritesDoNotBypassTheRemainingQuestionInTheSameBatch() {
    var store = mock(ApprovalStore.class);
    var approvals = new ApprovalResumption(store, null);
    var write =
        ToolUseBlock.builder().id("c-write").name(AgentToolNames.WRITE_DOC).input(Map.of()).build();
    var ask =
        ToolUseBlock.builder().id("c-ask").name(AgentToolNames.ASK_USER).input(Map.of()).build();
    var calls = List.of(write, ask);
    var applied =
        proposalSummary("p-doc", ProposalKind.DOCUMENT_CREATE.getCode(), 0L).toBuilder()
            .status(ProposalStatus.APPLIED.getCode())
            .build();
    var question = proposalSummary("p-ask", ProposalKind.USER_INPUT.getCode(), 0L);
    when(store.byCall(LEASE.ownerId(), LEASE.taskId(), LEASE.goalRevision(), write.getId()))
        .thenReturn(Optional.of(applied));
    when(store.byCall(LEASE.ownerId(), LEASE.taskId(), LEASE.goalRevision(), ask.getId()))
        .thenReturn(Optional.of(question));

    assertThat(approvals.pending(LEASE, calls).orElseThrow().proposalId()).isEqualTo(question.id());
    when(store.byCall(LEASE.ownerId(), LEASE.taskId(), LEASE.goalRevision(), ask.getId()))
        .thenReturn(
            Optional.of(question.toBuilder().status(ProposalStatus.APPLIED.getCode()).build()));
    assertThat(approvals.pending(LEASE, calls)).isEmpty();
  }
}
