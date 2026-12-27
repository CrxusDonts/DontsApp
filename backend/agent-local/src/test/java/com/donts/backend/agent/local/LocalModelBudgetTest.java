package com.donts.backend.agent.local;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.task.ParentRequestReservedException;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.time.Instant;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Callable;
import java.util.concurrent.Executors;
import org.junit.jupiter.api.Test;

class LocalModelBudgetTest {
  @Test
  void concurrentCompactionLeavesRoomForTheMainAnswer() throws Exception {
    var run = mock(LocalRun.class);
    var lease =
        RunLease.builder()
            .runId("run")
            .taskId("task")
            .conversationId("conversation")
            .ownerId(Conversation.OWNER_ID)
            .fencing(2)
            .goalRevision(1)
            .build();
    var prior =
        Conversation.Turn.builder()
            .requests(22)
            .settled(21)
            .steps(List.of())
            .children(List.of())
            .effects(List.of())
            .build();
    when(run.lease()).thenReturn(lease);
    when(run.turn()).thenReturn(prior);
    when(run.deadline()).thenReturn(Instant.now().plusSeconds(240));
    var input =
        Conversation.Input.builder()
            .operationId("operation")
            .text("压缩后继续回答")
            .provider("openai")
            .model("fixture")
            .access("read")
            .build();
    var ledger = new LocalModels(run, mock(CapabilitySnapshot.class), input, "offline");
    try (var workers = Executors.newVirtualThreadPerTaskExecutor()) {
      Callable<Boolean> derive =
          () -> {
            try {
              ledger.beginDelegatedRequest(lease, UUID.randomUUID().toString());
              return true;
            } catch (ParentRequestReservedException reserved) {
              return false;
            }
          };
      var first = workers.submit(derive);
      var second = workers.submit(derive);
      assertThat(first.get()).isNotEqualTo(second.get());
    }
    assertThat(ledger.remaining(lease).modelRequests()).isOne();
    var answer = ledger.beginRequest(lease, "main", false);
    assertThat(answer.remaining().modelRequests()).isOne();
    ledger.endRequest(lease, "main");
    assertThat(ledger.remaining(lease).modelRequests()).isZero();
    assertThatThrownBy(() -> ledger.beginRequest(lease, "another", false))
        .isInstanceOfSatisfying(
            BusinessException.class,
            failure -> assertThat(failure.getCode()).isEqualTo(ErrorCode.AGENT_BUDGET_EXHAUSTED));
  }
}
