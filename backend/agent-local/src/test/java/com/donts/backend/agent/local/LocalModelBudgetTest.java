package com.donts.backend.agent.local;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.ArgumentMatchers.argThat;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.task.ParentRequestReservedException;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelGate;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import io.agentscope.harness.agent.context.ContextBudgetExceededException;
import java.time.Instant;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.Executors;
import org.junit.jupiter.api.Test;

class LocalModelBudgetTest extends LocalScenario {
  @Test
  void overflowIsNotAnUnavailableModel() {
    var overflow = new ContextBudgetExceededException(64001, 64000);
    assertThat(LocalFailure.modelError(new IllegalStateException(overflow)))
        .isEqualTo("scope_required");
    assertThat(LocalFailure.modelError(new BusinessException(ErrorCode.AGENT_SCOPE_REQUIRED)))
        .isEqualTo("scope_required");
  }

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
    var selection =
        new LocalModel(
            GPT.profileId(),
            GPT.version(),
            MODEL_NAME,
            GPT.apiStyle(),
            new ModelExecutionOptions("high", 8192, 180),
            List.of("medium", "high"));
    var input =
        Conversation.Input.builder()
            .operationId("operation")
            .text("压缩后继续回答")
            .model(selection)
            .access("read")
            .build();
    var prior =
        Conversation.Turn.builder()
            .input(input)
            .requests(22)
            .settled(21)
            .steps(List.of())
            .children(List.of())
            .effects(List.of())
            .build();
    when(run.lease()).thenReturn(lease);
    when(run.turn()).thenReturn(prior);
    when(run.deadline()).thenReturn(Instant.now().plusSeconds(240));
    var ledger = new LocalModels(run, mock(CapabilitySnapshot.class));
    var selected = new SelectedTaskModel(ledger, factory, lease);
    selected.setModelGate(new AgentModelGate());
    assertThat(selected.resolveWindowSpec(null).effectiveSupportedEfforts())
        .containsExactly("medium", "high");
    when(model.stream(anyList(), any(), any())).thenReturn(answer("前文摘要"));
    try (var workers = Executors.newVirtualThreadPerTaskExecutor()) {
      Callable<Boolean> derive =
          () -> {
            try {
              selected.forCompaction().stream(List.of(), List.of(), null).blockLast();
              return true;
            } catch (ParentRequestReservedException reserved) {
              return false;
            }
          };
      var first = workers.submit(derive);
      var second = workers.submit(derive);
      assertThat(first.get()).isNotEqualTo(second.get());
    }
    verify(model).stream(
        anyList(), any(), argThat(options -> "medium".equals(options.getReasoningEffort())));
    assertThat(ledger.remaining(lease).modelRequests()).isOne();
    var answer = ledger.beginRequest(lease, "main", false);
    assertThat(answer.remaining().modelRequests()).isOne();
    assertThat(answer.model().version()).isEqualTo(selection.version());
    assertThat(answer.options()).isEqualTo(selection.options());
    ledger.endRequest(lease, "main");
    assertThat(ledger.remaining(lease).modelRequests()).isZero();
    assertThatThrownBy(() -> ledger.beginRequest(lease, "another", false))
        .isInstanceOfSatisfying(
            BusinessException.class,
            failure -> assertThat(failure.getCode()).isEqualTo(ErrorCode.AGENT_BUDGET_EXHAUSTED));
  }
}
