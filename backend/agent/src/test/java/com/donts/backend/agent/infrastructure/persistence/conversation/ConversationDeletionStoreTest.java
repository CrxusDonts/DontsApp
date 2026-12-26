package com.donts.backend.agent.infrastructure.persistence.conversation;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.infrastructure.events.EventSignal;
import com.donts.backend.agent.infrastructure.persistence.checkpoint.DurableSessionRecords;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.mockito.InOrder;
import org.springframework.beans.factory.ObjectProvider;

class ConversationDeletionStoreTest {
  private final ConversationDeletionMapper mapper = mock(ConversationDeletionMapper.class);

  @SuppressWarnings("unchecked")
  private final ObjectProvider<EventSignal> signals = mock(ObjectProvider.class);

  private final EventSignal signal = mock(EventSignal.class);

  private final DurableSessionRecords durable = mock(DurableSessionRecords.class);

  private final MybatisConversationDeletionStore store =
      new MybatisConversationDeletionStore(mapper, durable, signals);

  @Test
  void throwsNotFoundWhenConversationMissingOrForeign() {
    when(mapper.lockConversation("alice", "conv-missing")).thenReturn(null);

    assertThatThrownBy(() -> store.deleteConversation("alice", "conv-missing"))
        .isInstanceOfSatisfying(
            BusinessException.class,
            err -> assertThat(err.getCode()).isEqualTo(ErrorCode.NOT_FOUND));

    verify(mapper, never()).hasActiveWork(anyString(), anyString());
    verify(mapper, never()).deleteConversation(anyString(), anyString());
  }

  @Test
  void throwsConversationBusyWhenActiveTaskOrRunExists() {
    when(mapper.lockConversation("alice", "conv-busy")).thenReturn("conv-busy");
    when(mapper.hasActiveWork("alice", "conv-busy")).thenReturn(true);

    assertThatThrownBy(() -> store.deleteConversation("alice", "conv-busy"))
        .isInstanceOfSatisfying(
            BusinessException.class,
            err -> {
              assertThat(err.getCode()).isEqualTo(ErrorCode.AGENT_CONVERSATION_BUSY);
              assertThat(err.getCode().getStatus()).isEqualTo(409);
              assertThat(err.getCode().getCode()).isEqualTo("conversation_busy");
            });

    verify(mapper, never()).clearMemorySources(anyString(), anyString());
    verify(mapper, never()).deleteTasks(anyString(), anyString());
    verify(mapper, never()).deleteConversation(anyString(), anyString());
  }

  @Test
  void clearsNullableMemorySourcesDeletesDependentsInOrderAndSignals() {
    when(signals.getIfAvailable()).thenReturn(signal);
    when(durable.keys("alice", "conv-1")).thenReturn(List.of("session", "thread"));
    when(mapper.lockConversation("alice", "conv-1")).thenReturn("conv-1");
    when(mapper.hasActiveWork("alice", "conv-1")).thenReturn(false);
    when(mapper.deleteConversation("alice", "conv-1")).thenReturn(1);

    store.deleteConversation("alice", "conv-1");

    InOrder order = inOrder(mapper, signal);
    order.verify(mapper).lockConversation("alice", "conv-1");
    order.verify(mapper).hasActiveWork("alice", "conv-1");
    order.verify(mapper).clearMemorySources("alice", "conv-1");
    order.verify(mapper).deleteMemoryReviews("alice", "conv-1");
    order.verify(mapper).deleteConversationModelIdempotency("alice", "conv-1");
    order.verify(mapper).deleteStreamBatchIdempotency("alice", "conv-1");
    order.verify(mapper).deleteScopeSessionState("alice", "conv-1");
    order.verify(mapper).deleteDurableSession(List.of("session", "thread"));
    order.verify(mapper).deleteTaskMaterialReads("alice", "conv-1");
    order.verify(mapper).deleteTaskMaterials("alice", "conv-1");
    order.verify(mapper).deleteTaskMcpAccess("alice", "conv-1");
    order.verify(mapper).deleteTaskDeliveries("alice", "conv-1");
    order.verify(mapper).deleteTaskRevisions("alice", "conv-1");
    order.verify(mapper).deleteTaskActions("alice", "conv-1");
    order.verify(mapper).deleteStreamMessages("alice", "conv-1");
    order.verify(mapper).deleteExecutionItems("alice", "conv-1");
    order.verify(mapper).deleteExecutionResults("alice", "conv-1");
    order.verify(mapper).deleteDelegatedTasks("alice", "conv-1");
    order.verify(mapper).deleteExternalOperations("alice", "conv-1");
    order.verify(mapper).deleteProposals("alice", "conv-1");
    order.verify(mapper).deleteToolCalls("alice", "conv-1");
    order.verify(mapper).deleteModelCalls("alice", "conv-1");
    order.verify(mapper).deleteRuns("alice", "conv-1");
    order.verify(mapper).deleteSandboxRuns("alice", "conv-1");
    order.verify(mapper).deleteWorkspaceCheckpoints("alice", "conv-1");
    order.verify(mapper).deleteWorkspaceOutputVersions("alice", "conv-1");
    order.verify(mapper).deleteWorkspaceOutputs("alice", "conv-1");
    order.verify(mapper).deleteEpisodeEmbeddings("alice", "conv-1");
    order.verify(mapper).deleteConversationDocumentReads("alice", "conv-1");
    order.verify(mapper).deleteConversationCompactions("alice", "conv-1");
    order.verify(mapper).deleteConversationReferences("alice", "conv-1");
    order.verify(mapper).deleteConversationMessages("alice", "conv-1");
    order.verify(mapper).deleteForkMessages("alice", "conv-1");
    order.verify(mapper).deleteEvents("conv-1");
    order.verify(mapper).deleteCaptureGrants("alice", "conv-1");
    order.verify(mapper).deleteModelPrivateContext("alice", "conv-1");
    order.verify(mapper).deleteSchedules("alice", "conv-1");
    order.verify(mapper).deleteTasks("alice", "conv-1");
    order.verify(mapper).deleteConversation("alice", "conv-1");
    order.verify(signal).signal("conv-1");
  }
}
