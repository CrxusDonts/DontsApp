package com.donts.backend.agent;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatIllegalStateException;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.execution.port.ExecutionRecorder;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelRequestBinding;
import com.donts.backend.agent.application.model.dto.ModelView;
import com.donts.backend.agent.application.model.port.TaskModelRequestPort;
import com.donts.backend.agent.application.sandbox.dto.ExecutionInputs;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining;
import com.donts.backend.agent.application.task.dto.ExecutionPolicySnapshot;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.AnswerControl;
import com.donts.backend.agent.application.task.port.StreamSink;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.domain.task.model.ConversationExchange;
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.agent.infrastructure.engine.AgentRuntime;
import com.donts.backend.agent.infrastructure.engine.EnginePersistencePorts;
import com.donts.backend.agent.infrastructure.engine.RunBindings;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelFactory;
import com.donts.backend.agent.infrastructure.execution.task.AgentModelGate;
import com.donts.testing.agent.ContractModel;
import io.agentscope.core.state.InMemoryAgentStateStore;
import java.util.List;
import java.util.Set;
import java.util.function.Supplier;
import org.junit.jupiter.api.Test;

/** 只依赖 agent-core 的公开 API。宿主交付模型、租约与预算，框架实际执行历史拼接、流和断点。 */
class AgentRuntimeTest {
  @Test
  void embeddedHostRunsReadOnlyTurnWithoutContainerOrDatabase() {
    var lease = new RunLease("run", "task", "conversation", "owner", "session", 1, 1, null);
    var input = request(lease);
    var model = new ContractModel("test", "unused");
    var factory = mock(AgentModelFactory.class);
    when(factory.createBound(any(), any())).thenReturn(model);
    var requests = mock(TaskModelRequestPort.class);
    var budget = new ExecutionBudgetRemaining(120_000, 4);
    when(requests.beginRequest(eq(lease), anyString(), eq(false)))
        .thenAnswer(
            call ->
                ModelRequestBinding.builder()
                    .requestId(call.getArgument(1))
                    .ownerId(lease.ownerId())
                    .model(new ModelView("test", "test", "v1", true, "responses"))
                    .options(input.policy().initialOptions())
                    .remaining(budget)
                    .dispatchAllowed(true)
                    .build());
    var budgets = mock(TaskBudgetStore.class);
    when(budgets.remaining(lease)).thenReturn(budget);
    var fence = mock(TaskFence.class);
    when(fence.fenced(eq(lease), any()))
        .thenAnswer(call -> call.getArgument(1, Supplier.class).get());
    var ports =
        EnginePersistencePorts.builder()
            .fence(fence)
            .budgets(budgets)
            .history(mock(ExecutionRecorder.class))
            .streams(mock(AnswerControl.class))
            .build();
    var runtime =
        AgentRuntime.builder()
            .lease(lease)
            .control(() -> true)
            .models(requests)
            .factory(factory)
            .gate(new AgentModelGate())
            .ports(ports)
            .build();
    var state = new InMemoryAgentStateStore();
    var output = mock(StreamSink.class);
    RunBindings host = () -> RunBindings.Host.LOCAL;
    var write = Set.of(AgentToolNames.WRITE_FILE);
    var editable =
        input.capabilities().toBuilder()
            .executionInputs(new ExecutionInputs(List.of(), "UTC", false, List.of()))
            .toolNames(write)
            .askToolNames(write)
            .build();
    var blocked = input.toBuilder().capabilities(editable).build();
    assertThatIllegalStateException()
        .isThrownBy(() -> runtime.execute(blocked, output, state, host))
        .withMessageContaining("approval");
    verifyNoInteractions(requests, factory, output, fence);
    assertThat(state.exists(lease.ownerId(), lease.taskId())).isFalse();

    var result = runtime.execute(input, output, state, host);

    assertThat(result)
        .isInstanceOfSatisfying(
            EngineRunResult.Completed.class,
            done -> assertThat(done.candidateAnswer()).isEqualTo(ContractModel.SUMMARY));
    assertThat(model.transcripts())
        .singleElement()
        .asString()
        .containsSubsequence("青藤方案 Q17", input.goal());
    assertThat(state.exists(lease.ownerId(), lease.taskId())).isTrue();
    verify(output).accept(ContractModel.SUMMARY);
    verify(requests).settle(eq(lease), anyString(), any());
    verify(requests).endRequest(eq(lease), anyString());
  }

  private static RunInput request(RunLease lease) {
    var capabilities =
        CapabilitySnapshot.builder()
            .schemaVersion(CapabilitySnapshot.CURRENT_SCHEMA_VERSION)
            .taskId(lease.taskId())
            .admissionGoalRevision(lease.goalRevision())
            .toolNames(Set.of())
            .askToolNames(Set.of())
            .artifactKinds(Set.of())
            .mcpScopes(List.of())
            .executionInputs(new ExecutionInputs(List.of(), "UTC", true, List.of()))
            .build();
    var policy =
        ExecutionPolicySnapshot.builder()
            .ownerId(lease.ownerId())
            .taskId(lease.taskId())
            .modelId("test")
            .modelVersion("v1")
            .initialOptions(ModelExecutionOptions.defaults())
            .build();
    var exchange = new ConversationExchange("previous", "我们选哪个方案？", "青藤方案 Q17");
    return RunInput.builder()
        .lease(lease)
        .modelId(policy.modelId())
        .modelVersion(policy.modelVersion())
        .capabilities(capabilities)
        .policy(policy)
        .history(HistoryWindow.freeze(List.of(exchange)))
        .goal("简要总结上次决策")
        .build();
  }
}
