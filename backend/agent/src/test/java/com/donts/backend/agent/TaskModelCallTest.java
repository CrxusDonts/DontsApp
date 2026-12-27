package com.donts.backend.agent;

import static org.assertj.core.api.Assertions.*;
import static org.mockito.Mockito.*;

import com.donts.backend.agent.application.execution.port.ExecutionHistoryStore;
import com.donts.backend.agent.application.memory.port.PersonalMemoryStore;
import com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.infrastructure.engine.TaskExecutionMiddleware;
import com.donts.backend.agent.infrastructure.engine.cloud.HarnessFixture;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.event.AgentEvent;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.middleware.ModelCallInput;
import io.agentscope.core.model.Model;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CancellationException;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import reactor.core.publisher.Flux;
import reactor.core.scheduler.Schedulers;

class TaskModelCallTest {
  private final RunLease lease =
      new RunLease("run", "task", "conversation", "owner", "session", 1, 1, null);
  private final TaskBudgetStore budgets = mock(TaskBudgetStore.class);
  private final ExecutionHistoryStore history = mock(ExecutionHistoryStore.class);
  private final HarnessFixture fixture =
      new HarnessFixture(lease, CurrentEngineFixtures.policy(lease), budgets, history);
  private final Model provider = mock(Model.class);
  private final List<Msg> messages =
      List.of(Msg.builder().role(MsgRole.USER).textContent("question").build());

  @Test
  void refreshesMemoryWithoutChangingOriginalInputOrModel() {
    var memories = mock(PersonalMemoryStore.class);
    when(memories.recall(lease)).thenReturn("偏好简洁", "");
    when(budgets.remaining(lease)).thenReturn(new ExecutionBudgetRemaining(600000, 128));
    var selected = fixture.selected(provider);
    selected.bindPersonalMemory(memories, Schedulers.immediate());
    var requests = new ArrayList<List<Msg>>();
    when(provider.stream(anyList(), anyList(), any()))
        .thenAnswer(
            call -> {
              requests.add(call.getArgument(0));
              return Flux.empty();
            });
    var stream = stream(selected, true);
    stream.blockLast();
    stream.blockLast();
    assertThat(requests.getFirst().getFirst().getTextContent()).contains("偏好简洁");
    assertThat(requests.getLast()).containsExactlyElementsOf(messages);
    assertThat(messages).singleElement().extracting(Msg::getTextContent).isEqualTo("question");
    verify(budgets, times(2)).reserveModel(eq(lease), anyString(), eq(16384));
  }

  @Test
  void reservesOncePerSubscriptionBeforeInvokingProvider() {
    when(budgets.remaining(lease)).thenReturn(new ExecutionBudgetRemaining(600000, 128));
    var reservations = new AtomicInteger();
    doAnswer(ignored -> reservations.incrementAndGet())
        .when(budgets)
        .reserveModel(eq(lease), anyString(), eq(16384));
    var dispatches = new AtomicInteger();
    when(provider.stream(anyList(), anyList(), any()))
        .thenAnswer(
            call -> {
              assertThat(reservations).hasValue(dispatches.incrementAndGet());
              return Flux.empty();
            });
    var stream = stream(fixture.selected(provider), true);
    assertThat(reservations).hasValue(0);
    stream.blockLast();
    stream.blockLast();
    assertThat(dispatches).hasValue(2);
    var ids = ArgumentCaptor.forClass(String.class);
    verify(budgets, times(2)).reserveModel(eq(lease), ids.capture(), eq(16384));
    assertThat(ids.getAllValues()).doesNotHaveDuplicates();
  }

  @Test
  void revokedExecutionNeverReservesOrInvokesProvider() {
    var stream = stream(fixture.selected(provider), false);
    assertThatThrownBy(stream::blockLast).isInstanceOf(CancellationException.class);
    verifyNoInteractions(budgets, provider);
  }

  @Test
  void exhaustedBudgetNeverInvokesProvider() {
    when(budgets.remaining(lease)).thenReturn(new ExecutionBudgetRemaining(600000, 128));
    var failure = new IllegalStateException("budget exhausted");
    doThrow(failure).when(budgets).reserveModel(eq(lease), anyString(), eq(16384));
    var stream = stream(fixture.selected(provider), true);
    assertThatThrownBy(stream::blockLast).isSameAs(failure);
    verifyNoInteractions(provider);
  }

  @Test
  void missingPolicyCannotDispatchModelOrReserveBudget() {
    var missing = new HarnessFixture(lease, null, budgets, history);
    var snapshot = CurrentEngineFixtures.snapshot(lease, false, false);
    assertThatIllegalStateException().isThrownBy(() -> missing.middleware(snapshot));
    verifyNoInteractions(budgets, provider);
  }

  @Test
  void directProviderCannotBypassRequestBinding() {
    var stream = stream(provider, true);
    assertThatIllegalStateException()
        .isThrownBy(stream::blockLast)
        .withMessageContaining("Unbound");
    verifyNoInteractions(budgets, provider);
  }

  private Flux<AgentEvent> stream(Model model, boolean active) {
    var middleware =
        new TaskExecutionMiddleware(
            budgets,
            history,
            lease,
            fixture.policy(),
            CurrentEngineFixtures.snapshot(lease, false, false),
            () -> active,
            Schedulers.immediate(),
            Set.of(),
            null);
    var input = new ModelCallInput(messages, List.of(), null, model);
    return middleware.onModelCall(
        null,
        RuntimeContext.empty(),
        input,
        next -> {
          assertThat(next.messages()).isSameAs(input.messages());
          assertThat(next.model()).isSameAs(input.model());
          return next.model().stream(next.messages(), next.tools(), next.options())
              .thenMany(Flux.empty());
        });
  }
}
