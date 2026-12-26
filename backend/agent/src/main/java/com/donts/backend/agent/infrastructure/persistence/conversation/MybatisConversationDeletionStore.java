package com.donts.backend.agent.infrastructure.persistence.conversation;

import com.donts.backend.agent.application.conversation.port.ConversationDeletionStore;
import com.donts.backend.agent.infrastructure.events.EventSignal;
import com.donts.backend.agent.infrastructure.persistence.checkpoint.DurableSessionRecords;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

/** 基于 MyBatis 的单条会话级联删除持久化实现。 */
@Repository
@RequiredArgsConstructor
public class MybatisConversationDeletionStore implements ConversationDeletionStore {
  /** 会话级联删除专属 Mapper。 */
  private final ConversationDeletionMapper mapper;

  /** 当前会话的原生执行目录。 */
  private final DurableSessionRecords durable;

  /** 可选注入的会话 SSE 唤醒信号，提交后立即唤醒订阅者感知删除。 */
  private final ObjectProvider<EventSignal> signals;

  @Override
  @Transactional
  public void deleteConversation(String ownerId, String conversationId) {
    if (mapper.lockConversation(ownerId, conversationId) == null) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    if (mapper.hasActiveWork(ownerId, conversationId)) {
      throw new BusinessException(ErrorCode.AGENT_CONVERSATION_BUSY);
    }

    mapper.clearMemorySources(ownerId, conversationId);
    mapper.deleteMemoryReviews(ownerId, conversationId);
    mapper.deleteConversationModelIdempotency(ownerId, conversationId);
    mapper.deleteStreamBatchIdempotency(ownerId, conversationId);
    mapper.deleteScopeSessionState(ownerId, conversationId);
    List<String> keys = durable.keys(ownerId, conversationId);
    if (!keys.isEmpty()) {
      mapper.deleteDurableSession(keys);
    }

    deleteTaskArtifacts(ownerId, conversationId);
    deleteConversationArtifacts(ownerId, conversationId);

    mapper.deleteTasks(ownerId, conversationId);
    if (mapper.deleteConversation(ownerId, conversationId) != 1) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    signalAfterCommit(conversationId);
  }

  private void deleteTaskArtifacts(String ownerId, String conversationId) {
    mapper.deleteTaskMaterialReads(ownerId, conversationId);
    mapper.deleteTaskMaterials(ownerId, conversationId);
    mapper.deleteTaskMcpAccess(ownerId, conversationId);
    mapper.deleteTaskDeliveries(ownerId, conversationId);
    mapper.deleteTaskRevisions(ownerId, conversationId);
    mapper.deleteTaskActions(ownerId, conversationId);
    mapper.deleteStreamMessages(ownerId, conversationId);
    mapper.deleteExecutionItems(ownerId, conversationId);
    mapper.deleteExecutionResults(ownerId, conversationId);
    mapper.deleteDelegatedTasks(ownerId, conversationId);
    mapper.deleteExternalOperations(ownerId, conversationId);
    mapper.deleteProposals(ownerId, conversationId);
    mapper.deleteToolCalls(ownerId, conversationId);
    mapper.deleteModelCalls(ownerId, conversationId);
    mapper.deleteRuns(ownerId, conversationId);
    mapper.deleteSandboxRuns(ownerId, conversationId);
    mapper.deleteWorkspaceCheckpoints(ownerId, conversationId);
    mapper.deleteWorkspaceOutputVersions(ownerId, conversationId);
    mapper.deleteWorkspaceOutputs(ownerId, conversationId);
    mapper.deleteEpisodeEmbeddings(ownerId, conversationId);
  }

  private void deleteConversationArtifacts(String ownerId, String conversationId) {
    mapper.deleteConversationDocumentReads(ownerId, conversationId);
    mapper.deleteConversationCompactions(ownerId, conversationId);
    mapper.deleteConversationReferences(ownerId, conversationId);
    mapper.deleteConversationMessages(ownerId, conversationId);
    mapper.deleteForkMessages(ownerId, conversationId);
    mapper.deleteEvents(conversationId);
    mapper.deleteCaptureGrants(ownerId, conversationId);
    mapper.deleteModelPrivateContext(ownerId, conversationId);
    mapper.deleteSchedules(ownerId, conversationId);
  }

  private void signalAfterCommit(String conversationId) {
    EventSignal signal = signals == null ? null : signals.getIfAvailable();
    if (signal == null) {
      return;
    }
    if (TransactionSynchronizationManager.isSynchronizationActive()) {
      TransactionSynchronizationManager.registerSynchronization(
          new TransactionSynchronization() {
            @Override
            public void afterCommit() {
              signal.signal(conversationId);
            }
          });
    } else {
      signal.signal(conversationId);
    }
  }
}
