package com.donts.backend.agent.application.conversation.cloud;

import com.donts.backend.agent.application.approval.port.ApprovalSettingsStore;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationView;
import com.donts.backend.agent.application.conversation.cloud.dto.CreatedConversation;
import com.donts.backend.agent.application.conversation.cloud.dto.ForkAnchor;
import com.donts.backend.agent.application.conversation.cloud.dto.ForkedConversation;
import com.donts.backend.agent.application.conversation.cloud.port.ConversationStore;
import com.donts.backend.agent.application.model.cloud.dto.ConversationModelSelection;
import com.donts.backend.agent.application.model.cloud.dto.ModelSelection;
import com.donts.backend.agent.application.model.cloud.port.SessionModelAdmission;
import com.donts.backend.agent.domain.task.model.ApprovalMode;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * 会话生命周期应用编排器：在单事务内协调会话持久化、账号默认审批策略与跨存储模型选择初始化， 避免 {@code ConversationStore} 与 {@code
 * SessionModelAdmission} 在持久化层产生循环依赖。
 */
@Service
@RequiredArgsConstructor
public class ConversationCoordinator {
  /** 会话纯持久化端口。 */
  private final ConversationStore conversations;

  /** 会话模型选择准入与继承端口。 */
  private final SessionModelAdmission modelSelections;

  /** 可选注入的账号默认审批设置存储端口。 */
  private final ObjectProvider<ApprovalSettingsStore> approvalSettings;

  /** 幂等创建会话并初始化会话模型选择（默认审批模式）。 */
  @Transactional
  public ConversationView createConversation(
      SessionReference session, String operationId, ModelSelection initialSelection) {
    return createConversation(session, operationId, initialSelection, null);
  }

  /** 幂等创建会话并初始化会话模型选择与审批模式。 */
  @Transactional
  public ConversationView createConversation(
      SessionReference session,
      String operationId,
      ModelSelection initialSelection,
      ApprovalMode initialApprovalMode) {
    return createConversation(session, operationId, initialSelection, initialApprovalMode, null);
  }

  /** 幂等创建会话并初始化会话模型选择、审批模式与初始思考强度覆盖。 */
  @Transactional
  public ConversationView createConversation(
      SessionReference session,
      String operationId,
      ModelSelection initialSelection,
      ApprovalMode initialApprovalMode,
      String initialReasoningEffort) {
    String explicitMode = initialApprovalMode == null ? null : initialApprovalMode.getCode();
    ApprovalSettingsStore settings =
        approvalSettings == null ? null : approvalSettings.getIfAvailable();
    ApprovalMode resolvedMode =
        initialApprovalMode != null
            ? initialApprovalMode
            : (settings == null
                ? ApprovalMode.DEFAULT
                : settings
                    .find(session.ownerId())
                    .map(v -> ApprovalMode.fromCodeOrDefault(v.defaultMode()))
                    .orElse(ApprovalMode.DEFAULT));
    CreatedConversation created =
        conversations.insertOrReplayConversation(
            session.ownerId(),
            operationId,
            initialSelection,
            resolvedMode,
            explicitMode,
            initialReasoningEffort);
    ConversationView conversation = created.conversation();
    if (created.newlyCreated()) {
      modelSelections.initializeForSession(
          session, conversation.id(), initialSelection, initialReasoningEffort);
    } else {
      modelSelections.getForSession(session, conversation.id());
    }
    return conversation;
  }

  /** 在本人会话的稳定锚点冻结文字前缀并幂等创建独立分支会话。 */
  @Transactional
  public ConversationView forkConversation(
      SessionReference session, String source, String operationId, ForkAnchor anchor) {
    ConversationModelSelection selection = modelSelections.getForSession(session, source);
    ForkedConversation forked =
        conversations.insertOrReplayFork(session.ownerId(), source, operationId, anchor);
    if (forked.newlyCreated()) {
      modelSelections.initializeForkForSession(session, forked.conversation().id(), selection);
    }
    return forked.conversation();
  }
}
