package com.donts.backend.agent.application.approval;

import com.donts.backend.agent.application.approval.dto.ApprovalAction;
import com.donts.backend.agent.application.approval.dto.AutoApplyDocumentResult;
import com.donts.backend.agent.application.approval.dto.CaptureNoteContent;
import com.donts.backend.agent.application.approval.dto.CreateProposalContent;
import com.donts.backend.agent.application.approval.dto.DocumentCreateContent;
import com.donts.backend.agent.application.approval.dto.DocumentEditContent;
import com.donts.backend.agent.application.approval.dto.EditProposalContent;
import com.donts.backend.agent.application.approval.dto.LockedProposalContext;
import com.donts.backend.agent.application.approval.dto.McpAccessProposalContent;
import com.donts.backend.agent.application.approval.dto.McpActionProposalContent;
import com.donts.backend.agent.application.approval.dto.OperationReceipt;
import com.donts.backend.agent.application.approval.dto.ProposalKind;
import com.donts.backend.agent.application.approval.dto.ProposalStatus;
import com.donts.backend.agent.application.approval.dto.ProposalSummary;
import com.donts.backend.agent.application.approval.dto.SystemActionPayload;
import com.donts.backend.agent.application.approval.dto.SystemActionProposalContent;
import com.donts.backend.agent.application.approval.dto.UserInputAnswer;
import com.donts.backend.agent.application.approval.dto.UserInputContent;
import com.donts.backend.agent.application.approval.dto.UserInputProposalContent;
import com.donts.backend.agent.application.approval.dto.UserInputProtocol;
import com.donts.backend.agent.application.approval.dto.UserInputResponse;
import com.donts.backend.agent.application.approval.port.ApprovalStore;
import com.donts.backend.agent.application.capture.port.CaptureGrantStore;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationEventKind;
import com.donts.backend.agent.application.mcp.cloud.port.ExternalActionStore;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.domain.approval.ApprovalState.Decision;
import com.donts.backend.agent.domain.approval.ApprovalState.Outcome;
import com.donts.backend.agent.domain.task.model.TaskBlockerCode;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.capture.api.CaptureAgentApi;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.identity.api.ExecutionIdentity;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import com.donts.backend.knowledge.api.KnowledgeApi;
import com.donts.backend.knowledge.api.KnowledgeEditApi;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * 提案决断与正式业务写入编排服务：通过穷尽 switch(ProposalContent) 协调知识文档、收集条目、
 * 通用系统操作、作品绑定、外部 MCP 派发与用户澄清恢复，保持会话行锁、幂等表、设备会话复核与状态事件的单一事务原子性。
 */
@Service
public class ProposalDecisions {
  /** 修订冲突阻断原因编码。 */
  private static final String REASON_REVISION_CONFLICT = "revision_conflict";

  /** 用户拒绝提案阻断原因编码。 */
  private static final String REASON_PROPOSAL_REJECTED = "proposal_rejected";

  /** 提案纯持久化端口。 */
  private final ApprovalStore approvals;

  /** 外部 MCP 操作审批与核实端口。 */
  private final ExternalActionStore external;

  /** 知识库公开创建入口。 */
  private final KnowledgeApi knowledge;

  /** 知识库公开基准修订校验与正文提交入口。 */
  private final KnowledgeEditApi edits;

  /** 收集模块公开条目创建入口。 */
  private final CaptureAgentApi captures;

  /** 设备会话级收集自动授权存储端口。 */
  private final CaptureGrantStore captureGrants;

  /** 可信设备会话与撤销状态核验入口。 */
  private final ExecutionIdentity identity;

  /** 运行租约围栏端口（用于自动收集应用）。 */
  private final TaskFence fence;

  /** 通用系统操作领域执行器注册表。 */
  private final SystemActionExecutorRegistry systemActions;

  @Autowired
  public ProposalDecisions(
      ApprovalStore approvals,
      ExternalActionStore external,
      KnowledgeApi knowledge,
      KnowledgeEditApi edits,
      CaptureAgentApi captures,
      CaptureGrantStore captureGrants,
      ExecutionIdentity identity,
      TaskFence fence,
      SystemActionExecutorRegistry systemActions) {
    this.approvals = approvals;
    this.external = external;
    this.knowledge = knowledge;
    this.edits = edits;
    this.captures = captures;
    this.captureGrants = captureGrants;
    this.identity = identity;
    this.fence = fence;
    this.systemActions =
        systemActions == null ? new SystemActionExecutorRegistry(List.of()) : systemActions;
  }

  public ProposalDecisions(
      ApprovalStore approvals,
      ExternalActionStore external,
      KnowledgeApi knowledge,
      KnowledgeEditApi edits,
      CaptureAgentApi captures,
      CaptureGrantStore captureGrants,
      ExecutionIdentity identity,
      TaskFence fence) {
    this(
        approvals,
        external,
        knowledge,
        edits,
        captures,
        captureGrants,
        identity,
        fence,
        new SystemActionExecutorRegistry(List.of()));
  }

  /**
   * 批准一条待确认提案，按强类型 ProposalContent 穷尽分派正式业务写入并在同一事务提交回执与续跑状态。
   *
   * @param session 发起批准的可信设备会话
   * @param proposalId 提案标识
   * @param operationId 幂等操作标识（已校验为 UUID）
   * @param digest 必须匹配的提案正文摘要
   * @return 决断后的提案公开摘要
   */
  @Transactional
  public ProposalSummary confirm(
      SessionReference session, String proposalId, String operationId, String digest) {
    // 1. 先检查提案类型；MCP 外部操作有独立的异步派发队列与连接锁协议，用户澄清禁止走 confirm。
    ProposalSummary initial = approvals.inspect(session.ownerId(), proposalId);
    ProposalKind initialKind = ProposalKind.fromCode(initial.kind());
    if (initialKind == ProposalKind.USER_INPUT || initialKind == ProposalKind.MCP_ACCESS) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    if (initialKind == ProposalKind.MCP_ACTION) {
      return external.approve(session, proposalId, operationId, digest);
    }

    // 2. 宿主持有会话锁，决定、正文和回执一同提交。事务回滚时不留下执行中的外部动作。
    LockedProposalContext ctx = lock(session, proposalId, digest);
    ProposalSummary proposal = ctx.proposal();
    Decision decision = decide(session, ctx, operationId, ApprovalAction.CONFIRM, digest);
    if (decision == Decision.REPLAY) {
      return proposal;
    }
    if (decision == Decision.EXPIRE) {
      return expired(session, proposal);
    }

    // 3. 编辑基准修订冲突由写入分支标记并阻塞任务。
    OperationReceipt receipt = executeConfirmWrite(session, ctx);
    if (receipt == null) {
      return approvals.inspect(session.ownerId(), proposalId);
    }
    approvals.markResolved(
        proposalId,
        ProposalStatus.fromState(decision.next().settle(Outcome.SUCCESS)),
        receipt,
        null);
    if (ctx.workflowBacked()
        && (ctx.content().kind() == ProposalKind.DOCUMENT_CREATE
            || ctx.content().kind() == ProposalKind.DOCUMENT_EDIT)) {
      String answer = ctx.content().kind() == ProposalKind.DOCUMENT_CREATE ? "文章已创建。" : "图表已更新。";
      String evidence = JsonUtils.toJson(Map.of("policy", "document_workflow", "receipt", receipt));
      approvals.completeWorkflowTask(
          session.ownerId(), proposal.taskId(), proposal.goalRevision(), answer, evidence);
    } else {
      approvals.requeueIfIdleAndNotify(
          session.ownerId(),
          proposal.taskId(),
          proposal.goalRevision(),
          ConversationEventKind.APPROVAL);
    }
    return approvals.inspect(session.ownerId(), proposalId);
  }

  /**
   * 尝试在运行租约内自动应用收集提案；当 bypass 为 true 时跳过设备级授权检查并标记 autoApproved，
   * 否则仅消费本设备有效收集授权，未命中返回 false 等待人工确认。
   *
   * @param lease 当前运行租约
   * @param proposalId 收集提案标识
   * @param bypass 是否为 Bypass 模式
   * @return 自动应用成功返回 true
   */
  @Transactional
  public boolean autoCapture(RunLease lease, String proposalId, boolean bypass) {
    return fence.fenced(
        lease, () -> writeApplier().autoCaptureInsideFence(lease, proposalId, bypass));
  }

  /**
   * Bypass 模式下在运行租约内自动应用文档新建/编辑提案。
   * 遇编辑基准修订冲突时仅标记提案 CONFLICTED 并作废同任务其他待批提案，由执行引擎交回 TaskRunner 收口。
   *
   * @param lease 当前运行租约
   * @param proposalId 文档提案标识
   * @return 自动应用结果（已应用或修订冲突）
   */
  @Transactional
  public AutoApplyDocumentResult autoApplyDocument(RunLease lease, String proposalId) {
    return fence.fenced(
        lease, () -> writeApplier().autoApplyDocumentInsideFence(lease, proposalId));
  }

  /**
   * Bypass 模式下单事务创建自动批准的新建文档提案并立即调用 KnowledgeApi 落盘。
   *
   * @param lease 当前运行租约
   * @param callId 工具调用标识
   * @param content 新建文档提案内容
   * @return 权威落盘回执
   */
  @Transactional
  public OperationReceipt createAutoApprovedCreate(
      RunLease lease, String callId, CreateProposalContent content) {
    return fence.fenced(
        lease, () -> writeApplier().createAutoApprovedCreateInsideFence(lease, callId, content));
  }

  /**
   * Bypass 模式下单事务校验修订、创建自动批准的文档编辑提案并立即调用 KnowledgeEditApi 落盘；
   * 基准修订已漂移时零写入并返回空。
   *
   * @param lease 当前运行租约
   * @param callId 工具调用标识
   * @param documentId 目标文档标识
   * @param content 文档编辑提案内容
   * @return 权威落盘回执，基准修订漂移时返回空
   */
  @Transactional
  public Optional<OperationReceipt> createAutoApprovedEdit(
      RunLease lease, String callId, String documentId, EditProposalContent content) {
    return fence.fenced(
        lease,
        () -> writeApplier().createAutoApprovedEditInsideFence(lease, callId, documentId, content));
  }

  /**
   * Bypass 模式下单事务创建自动批准的通用系统操作提案并立即执行落盘；
   * 若提案声明 {@code requiresExplicitApproval = true} 则强制拒绝自动批准。
   *
   * @param lease 当前运行租约
   * @param callId 工具调用标识
   * @param payload 系统操作冻结载荷
   * @return 权威执行回执
   */
  @Transactional
  public OperationReceipt createAutoApprovedSystemAction(
      RunLease lease, String callId, SystemActionPayload payload) {
    if (payload == null
        || payload.detail() == null
        || payload.detail().requiresExplicitApproval()) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return fence.fenced(
        lease,
        () -> writeApplier().createAutoApprovedSystemActionInsideFence(lease, callId, payload));
  }

  /**
   * 拒绝一条待审批提案，作废同任务其余待批提案并将任务置为受阻态。
   *
   * @param session 可信设备会话
   * @param proposalId 提案标识
   * @param operationId 幂等操作标识
   * @param digest 必须匹配的提案摘要
   * @return 拒绝后的提案摘要
   */
  @Transactional
  public ProposalSummary reject(
      SessionReference session, String proposalId, String operationId, String digest) {
    LockedProposalContext ctx = lock(session, proposalId, digest);
    ProposalSummary proposal = ctx.proposal();
    if (ctx.content() instanceof McpAccessProposalContent
        && !session.digest().equals(ctx.taskSessionDigest())) {
      throw new BusinessException(ErrorCode.UNAUTHENTICATED);
    }
    Decision decision = decide(session, ctx, operationId, ApprovalAction.REJECT, digest);
    if (decision == Decision.REPLAY) {
      return proposal;
    }
    if (decision == Decision.EXPIRE) {
      return expired(session, proposal);
    }
    approvals.markResolved(proposalId, ProposalStatus.fromState(decision.next()), null, null);
    if (ctx.content() instanceof McpAccessProposalContent) {
      approvals.requeueIfIdleAndNotify(
          session.ownerId(),
          proposal.taskId(),
          proposal.goalRevision(),
          ConversationEventKind.APPROVAL);
      return approvals.inspect(session.ownerId(), proposalId);
    }
    approvals.invalidatePending(proposal.taskId(), ProposalStatus.CANCELLED);
    approvals.blockTask(
        session.ownerId(),
        proposal.taskId(),
        REASON_PROPOSAL_REJECTED,
        ConversationEventKind.APPROVAL);
    return approvals.inspect(session.ownerId(), proposalId);
  }

  /**
   * 提交用户对结构化澄清问题的答复或跳过决定，保存回执并在无剩余待决提案时恢复任务继续执行。
   *
   * @param session 可信设备会话
   * @param proposalId 提案标识
   * @param operationId 幂等操作标识
   * @param digest 必须匹配的提案摘要
   * @param skipped 是否选择跳过
   * @param answers 用户回答列表
   * @return 更新后的提案摘要
   */
  @Transactional
  public ProposalSummary respond(
      SessionReference session,
      String proposalId,
      String operationId,
      String digest,
      boolean skipped,
      List<UserInputAnswer> answers) {
    // 1. 确认提案属于此次用户澄清。
    LockedProposalContext ctx = lock(session, proposalId, digest);
    ProposalSummary proposal = ctx.proposal();
    if (!(ctx.content() instanceof UserInputProposalContent userInputContent)) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    // 2. 规范化用户提交内容并计算含答复体的操作指纹，防止同操作键覆盖不同回答。
    UserInputContent prompt = userInputContent.prompt();
    UserInputResponse normalizedNoTs =
        UserInputProtocol.normalizeSubmission(prompt, skipped, answers, null);
    String canonicalPayload =
        JsonUtils.toJson(
            Map.of("skipped", normalizedNoTs.skipped(), "answers", normalizedNoTs.answers()));
    String submissionDigest = DigestUtils.sha256Hex(digest + ":" + canonicalPayload);
    Decision decision = decide(session, ctx, operationId, ApprovalAction.RESPOND, submissionDigest);
    if (decision == Decision.REPLAY) {
      return proposal;
    }
    if (decision == Decision.EXPIRE) {
      return expired(session, proposal);
    }
    Instant now = Instant.now();
    UserInputResponse finalResponse =
        normalizedNoTs.toBuilder().respondedAt(now.toString()).build();
    OperationReceipt receipt =
        OperationReceipt.builder()
            .action(ProposalKind.USER_INPUT.getCode())
            .targetId(proposal.id())
            .operationId(operationId)
            .revision(1L)
            .resultHash(DigestUtils.sha256Hex(canonicalPayload))
            .changedBlockIds(List.of())
            .build();
    approvals.markResolved(
        proposalId,
        ProposalStatus.fromState(decision.next().settle(Outcome.SUCCESS)),
        receipt,
        finalResponse);
    approvals.requeueIfIdleAndNotify(
        session.ownerId(),
        proposal.taskId(),
        proposal.goalRevision(),
        ConversationEventKind.APPROVAL);
    return approvals.inspect(session.ownerId(), proposalId);
  }

  private OperationReceipt executeConfirmWrite(
      SessionReference session, LockedProposalContext ctx) {
    ProposalSummary proposal = ctx.proposal();
    ProposalWriteApplier applier = writeApplier();
    return switch (ctx.content()) {
      case DocumentCreateContent createContent ->
          applier.applyDocumentCreate(session.ownerId(), createContent.payload());
      case DocumentEditContent editContent -> {
        // 既有文章编辑严格复核基准修订，修订漂移时标记 CONFLICTED 并阻塞任务，不覆盖他人修改。
        if (!edits.currentRevision(
            session.ownerId(), editContent.documentId(), proposal.baseRevision())) {
          failAndBlock(
              session.ownerId(), proposal, ProposalStatus.CONFLICTED, REASON_REVISION_CONFLICT);
          yield null;
        }
        yield applier.applyDocumentEdit(
            session.ownerId(), editContent.documentId(), editContent.payload());
      }
      case CaptureNoteContent captureContent ->
          applier.applyCapture(session.ownerId(), proposal.id(), captureContent.note());
      case SystemActionProposalContent systemAction ->
          applier.applySystemAction(session.ownerId(), proposal.id(), systemAction.payload());
      case McpActionProposalContent ignored ->
          throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
      case McpAccessProposalContent ignored ->
          throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
      case UserInputProposalContent ignored ->
          throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    };
  }

  private ProposalWriteApplier writeApplier() {
    return new ProposalWriteApplier(
        approvals, knowledge, edits, captures, captureGrants, identity, systemActions);
  }

  private LockedProposalContext lock(SessionReference session, String proposalId, String digest) {
    LockedProposalContext ctx = approvals.lockForDecision(session.ownerId(), proposalId);
    if (digest == null || !digest.equals(ctx.proposal().digest())) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    return ctx;
  }

  /** 仅在同一事务内调用。原决定可在任务结束后读取，新的执行权必须经过宿主授权。 */
  private Decision decide(
      SessionReference session,
      LockedProposalContext ctx,
      String operation,
      ApprovalAction action,
      String digest) {
    ProposalSummary proposal = ctx.proposal();
    ProposalStatus status = ProposalStatus.fromCode(proposal.status());
    boolean retry =
        approvals
            .checkOperation(
                session.ownerId(), operation, proposal.id(), action.getCode() + ":" + digest)
            .isPresent();
    // 已取消的澄清只回显原状态。不同操作号也不能把迟到的答复交给新任务。
    boolean readOnly =
        switch (action) {
          case CONFIRM ->
              status == ProposalStatus.APPLIED
                  && (ctx.content() instanceof DocumentCreateContent
                      || ctx.content() instanceof DocumentEditContent);
          case REJECT -> status == ProposalStatus.REJECTED;
          case RESPOND -> status == ProposalStatus.CANCELLED;
          case AUTHORIZE_MCP -> false;
        };
    Decision decision =
        status
            .getState()
            .decide(
                action != ApprovalAction.REJECT,
                retry || readOnly,
                !proposal.expiresAt().isAfter(Instant.now()));
    if (decision == Decision.CONFLICT) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    if (decision == Decision.REPLAY) {
      return decision;
    }
    validateActiveDecisionState(session, ctx);
    approvals.recordOperation(session.ownerId(), operation, proposal.id(), action, digest);
    return decision;
  }

  private ProposalSummary expired(SessionReference session, ProposalSummary proposal) {
    return failAndBlock(
        session.ownerId(),
        proposal,
        ProposalStatus.EXPIRED,
        TaskBlockerCode.PROPOSAL_EXPIRED.getCode());
  }

  private void validateActiveDecisionState(SessionReference session, LockedProposalContext ctx) {
    if (!identity.isActive(session)
        || !identity.isActive(new SessionReference(session.ownerId(), ctx.taskSessionDigest()))) {
      throw new BusinessException(ErrorCode.UNAUTHENTICATED);
    }
    if (TaskStatus.fromCode(ctx.taskStatus()) != TaskStatus.WAITING_CONFIRMATION
        || ctx.taskGoalRevision() != ctx.proposal().goalRevision()) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
  }

  private ProposalSummary failAndBlock(
      String ownerId, ProposalSummary proposal, ProposalStatus status, String reason) {
    approvals.markResolved(proposal.id(), status, null, null);
    approvals.invalidatePending(proposal.taskId(), ProposalStatus.CANCELLED);
    approvals.blockTask(ownerId, proposal.taskId(), reason, ConversationEventKind.APPROVAL);
    return approvals.inspect(ownerId, proposal.id());
  }
}
