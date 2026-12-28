package com.donts.backend.agent.infrastructure.engine.model;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelProfileView;
import com.donts.backend.agent.application.model.port.TaskModelRequestPort;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.infrastructure.engine.context.ContextCompactionMiddleware;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.middleware.ModelCallInput;
import io.agentscope.core.middleware.ModelRequestPreparer;
import io.agentscope.core.middleware.ReasoningInput;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.GenerateOptions;
import io.agentscope.core.model.Model;
import io.agentscope.core.state.AgentState;
import io.agentscope.harness.agent.context.ContextBudgetExceededException;
import io.agentscope.harness.agent.context.ContextPolicy;
import io.agentscope.harness.agent.context.HarnessContextBuilder;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import reactor.core.publisher.Flux;
import reactor.core.scheduler.Schedulers;

class HarnessContextWindowTest {
  @Test
  void harnessUsesTheSameWindowAsCompactionIncludingAfterModelSwitch() {
    TaskModelRequestPort selections = mock(TaskModelRequestPort.class);
    RunLease lease = RunLease.builder().ownerId("owner").taskId("task").runId("run").build();
    SelectedTaskModel model = new SelectedTaskModel(selections, null, lease);
    ModelExecutionOptions large = new ModelExecutionOptions(null, 65536, 180, "model_default");
    ModelProfileView profile =
        ModelProfileView.builder().modelName("gemini-4-hydrogen").options(large).build();
    when(selections.currentProfile(lease)).thenReturn(Optional.of(profile));
    Msg message = Msg.builder().role(MsgRole.USER).textContent("a".repeat(170000)).build();
    GenerateOptions options = GenerateOptions.builder().maxTokens(4096).build();
    ModelCallInput input = new ModelCallInput(List.of(message), List.of(), options, model);
    var runtime = RuntimeContext.builder().userId("owner").sessionId("run").build();
    var builder = new HarnessContextBuilder(ContextPolicy.defaults(), null, null);
    assertThat(ContextPolicy.defaults().estimator().estimate(input).tokens()).isGreaterThan(64000);
    model.resolveWindowSpec(large);
    assertThat(model.getContextWindowSize()).isEqualTo(1048576);
    var purpose = ModelRequestPreparer.Purpose.REASONING;
    assertThat(builder.prepare(null, runtime, input, "large", purpose).block()).isNotNull();

    var small = new ModelExecutionOptions(null, 4096, 180, "explicit", 32768);
    when(selections.currentEffectiveOptions(lease)).thenReturn(Optional.of(small));
    model.resolveWindowSpec(large);
    assertThat(model.getContextWindowSize()).isEqualTo(32768);
    assertThatThrownBy(() -> builder.prepare(null, runtime, input, "small", purpose).block())
        .isInstanceOf(ContextBudgetExceededException.class);
  }

  @ParameterizedTest
  @ValueSource(booleans = {false, true})
  void restoredCheckpointThatFailsNativePreflightIsCompactedBeforeOneRetry(
      boolean providerRejects) {
    RunLease lease = RunLease.builder().ownerId("owner").taskId("task").runId("resume").build();
    TaskModelRequestPort selections = mock(TaskModelRequestPort.class);
    var options = new ModelExecutionOptions(null, 4096, 180, "explicit", 12000);
    when(selections.currentProfile(lease)).thenReturn(Optional.empty());
    var model = new SelectedTaskModel(selections, null, lease);
    Model summary = mock(Model.class);
    when(summary.stream(anyList(), anyList(), any()))
        .thenReturn(
            Flux.just(
                new ChatResponse(
                    "summary",
                    List.of(TextBlock.builder().text("已核对编号 Q8").build()),
                    null,
                    null,
                    "completed")));
    var middleware =
        new ContextCompactionMiddleware(
            summary,
            null,
            lease,
            () -> model.resolveWindowSpec(options),
            () -> true,
            Schedulers.immediate(),
            AgentTracer.noop());
    AgentState saved = AgentState.builder().userId("owner").sessionId("task").build();
    saved
        .contextMutable()
        .add(Msg.builder().role(MsgRole.USER).textContent("a".repeat(12000)).build());
    saved
        .contextMutable()
        .add(Msg.builder().role(MsgRole.USER).textContent("b".repeat(12000)).build());
    AgentState restored = AgentState.fromJsonString(saved.toJson());
    var runtime = RuntimeContext.builder().agentState(restored).build();
    var builder = new HarnessContextBuilder(ContextPolicy.defaults(), null, null);
    var attempts = new AtomicInteger();
    var input = new ReasoningInput(restored.getContext(), List.of(), null);
    var reasoning =
        middleware.onReasoning(
            null,
            runtime,
            input,
            prepared -> {
              attempts.incrementAndGet();
              assertThat(prepared.options().getMaxTokens()).isEqualTo(4096);
              var call =
                  new ModelCallInput(
                      prepared.messages(), prepared.tools(), prepared.options(), model);
              if (providerRejects && attempts.get() > 1) {
                throw new ContextWindowOverflowException("provider_overflow");
              }
              return builder
                  .prepare(
                      null,
                      runtime,
                      call,
                      "resume-" + attempts.get(),
                      ModelRequestPreparer.Purpose.REASONING)
                  .thenMany(Flux.empty());
            });
    if (providerRejects) {
      assertThatThrownBy(reasoning::blockLast)
          .isInstanceOfSatisfying(
              BusinessException.class,
              ex -> assertThat(ex.getCode()).isEqualTo(ErrorCode.AGENT_SCOPE_REQUIRED));
    } else {
      reasoning.blockLast();
    }
    assertThat(attempts.get()).isEqualTo(2);
    verify(summary).stream(anyList(), anyList(), any());
    AgentState next = AgentState.fromJsonString(restored.toJson());
    assertThat(next.getContext()).hasSize(2);
    assertThat(next.getContext().getFirst().getTextContent()).contains("编号 Q8");
    assertThat(next.getContext().getLast().getTextContent()).isEqualTo("b".repeat(12000));
  }
}
