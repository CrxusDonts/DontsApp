package com.donts.backend.agent.embedding;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatIllegalStateException;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.spy;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.capability.TaskToolCatalog;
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
import com.donts.backend.agent.infrastructure.engine.LeaseExecutionContext;
import com.donts.backend.agent.infrastructure.engine.RunBindings;
import com.donts.backend.agent.infrastructure.engine.RunBindings.Host;
import com.donts.backend.agent.infrastructure.engine.RunToolRegistry;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelGate;
import com.donts.backend.agent.infrastructure.engine.model.RuntimeModelFactory;
import com.donts.testing.agent.ContractModel;
import com.donts.testing.agent.PromptFixtures;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.model.ToolSchema;
import io.agentscope.core.state.InMemoryAgentStateStore;
import io.agentscope.core.tool.ToolBase;
import io.agentscope.core.tool.ToolCallParam;
import io.agentscope.core.tool.ToolSuspendException;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.function.Supplier;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.ArgumentCaptor;
import reactor.core.publisher.Mono;

/** 只依赖 agent-core 的公开 API。宿主交付模型、租约与预算，框架实际执行历史拼接、流和断点。 */
class AgentRuntimeTest {
  private final RunLease lease =
      new RunLease("run", "task", "conversation", "owner", "session", 1, 1, null);
  private final RunInput input = request(lease);
  private final ContractModel model = spy(new ContractModel("test", AgentToolNames.WRITE_FILE));
  private final RuntimeModelFactory factory = mock(RuntimeModelFactory.class);
  private final TaskModelRequestPort requests = mock(TaskModelRequestPort.class);
  private final TaskFence fence = mock(TaskFence.class);
  private final InMemoryAgentStateStore state = new InMemoryAgentStateStore();
  private final StreamSink output = mock(StreamSink.class);
  private final AgentRuntime runtime;

  AgentRuntimeTest() {
    when(factory.createBound(any(), any())).thenReturn(model);
    var budget = new ExecutionBudgetRemaining(120_000, 8);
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
    when(fence.fenced(eq(lease), any()))
        .thenAnswer(call -> call.getArgument(1, Supplier.class).get());
    var ports =
        EnginePersistencePorts.builder()
            .fence(fence)
            .budgets(budgets)
            .history(mock(ExecutionRecorder.class))
            .streams(mock(AnswerControl.class))
            .build();
    runtime =
        AgentRuntime.builder()
            .lease(lease)
            .control(() -> true)
            .models(requests)
            .factory(factory)
            .gate(new AgentModelGate())
            .ports(ports)
            .build();
  }

  @Test
  void rejectsMissingApprovalBeforeOpeningARequestOrCheckpoint() {
    assertThatIllegalStateException()
        .isThrownBy(() -> runtime.execute(editable(), output, state, () -> Host.LOCAL))
        .withMessageContaining("approval");
    verifyNoInteractions(requests, factory, output, fence);
    assertThat(state.exists(lease.ownerId(), lease.taskId())).isFalse();
  }

  @ParameterizedTest
  @ValueSource(booleans = {false, true})
  void embeddedHostRunsReadOnlyTurnWithoutContainerOrDatabase(boolean workspace) {
    Set<String> names = workspace ? Set.of(AgentToolNames.READ_FILE) : Set.of();
    var request = readOnly(names);
    var host = new LocalHost(workspace ? List.of(read()) : List.of(), Optional.empty());
    assertThatIllegalStateException().isThrownBy(() -> AgentRuntime.validate(request, Host.CLOUD));
    model.reply(ContractModel.SUMMARY);
    var result = runtime.execute(request, output, state, host);

    assertThat(result)
        .isInstanceOfSatisfying(
            EngineRunResult.Completed.class,
            done -> assertThat(done.candidateAnswer()).isEqualTo(ContractModel.SUMMARY));
    ArgumentCaptor<List<Msg>> messages = ArgumentCaptor.captor();
    ArgumentCaptor<List<ToolSchema>> tools = ArgumentCaptor.captor();
    verify(model).stream(messages.capture(), tools.capture(), any());
    assertThat(tools.getValue())
        .extracting(ToolSchema::getName)
        .containsExactlyInAnyOrderElementsOf(names);
    assertThat(messages.getValue().getFirst().getTextContent())
        .contains("本机")
        .doesNotContain("dontsapp-ref:");
    assertThat(messages.getValue())
        .extracting(Msg::getTextContent)
        .containsSubsequence("青藤方案 Q17", input.goal());
    assertThat(state.exists(lease.ownerId(), lease.taskId())).isTrue();
    verify(output).accept(ContractModel.SUMMARY);
    verify(requests).settle(eq(lease), anyString(), any());
    verify(requests).endRequest(eq(lease), anyString());
  }

  @Test
  void rejectsDuplicateUnauthorizedAndMissingToolsBeforeCallingTheModel() {
    var request = readOnly(Set.of(AgentToolNames.READ_FILE));
    var registry = new RunToolRegistry(request.capabilities());
    registry.add(read());
    assertThatIllegalStateException().isThrownBy(() -> registry.add(read()));
    assertThatIllegalStateException()
        .isThrownBy(() -> new RunToolRegistry(input.capabilities()).add(read()));
    assertThatIllegalStateException()
        .isThrownBy(
            () -> AgentRuntime.validate(readOnly(Set.of(AgentToolNames.READ_DOC)), Host.LOCAL));
    assertThatIllegalStateException()
        .isThrownBy(() -> runtime.execute(request, output, state, () -> Host.LOCAL))
        .withMessageContaining("Unexpected implicit tools");
    verifyNoInteractions(requests, factory);
  }

  @Test
  void restrictingCloudSandboxDoesNotRetainHostFileAccess() {
    var original = PromptFixtures.snapshot(Set.of(), true, false, false);
    assertThat(original.toolNames()).contains(AgentToolNames.READ_FILE);
    assertThat(TaskToolCatalog.expected(original.restrictToReadOnly()))
        .doesNotContainAnyElementsOf(AgentToolNames.SANDBOX_NAMES);
  }

  @Test
  void receiptsThatArriveBeforeSuspensionContinueAcrossSuccessiveModelTurns() {
    // 宿主在框架派发挂起通知前已经收到决定。每一轮都必须先接回对应回执，再处理下一项。
    var expected = List.of("提纲", "正文", "附录", "索引");
    var saved = new LinkedHashMap<String, String>();
    model.write(expected.getFirst());
    var approvals = mock(RunBindings.Approvals.class);
    when(approvals.pending(eq(lease), any())).thenReturn(Optional.empty());
    when(approvals.receipts(eq(lease), any(), any()))
        .thenAnswer(
            invocation -> {
              List<ToolUseBlock> calls = invocation.getArgument(1);
              assertThat(calls).hasSize(1);
              var call = calls.getFirst();
              assertThat(saved).doesNotContainKey(call.getId());
              saved.put(call.getId(), call.getInput().get("content").toString());
              if (saved.size() < expected.size()) {
                model.write(expected.get(saved.size()));
              }
              return List.of(
                  ToolResultBlock.text("已登记 " + saved.get(call.getId()))
                      .withIdAndName(call.getId(), call.getName()));
            });
    var write =
        new ToolBase(
            ToolBase.builder()
                .name(AgentToolNames.WRITE_FILE)
                .description("登记条目")
                .inputSchema(Map.of("type", "object"))) {
          @Override
          public Mono<ToolResultBlock> callAsync(ToolCallParam param) {
            return Mono.error(new ToolSuspendException(param.getToolUseBlock().getId()));
          }
        };
    var host = new LocalHost(List.of(write), Optional.of(approvals));
    var result = runtime.execute(editable(), output, state, host);
    assertThat(result).isInstanceOf(EngineRunResult.Completed.class);
    assertThat(saved.values()).containsExactlyElementsOf(expected);
    assertThat(model.prompts()).hasSize(5);
    assertThat(model.prompts().getLast())
        .containsSubsequence("已登记 提纲", "已登记 正文", "已登记 附录", "已登记 索引");
    verify(requests, times(5)).settle(eq(lease), anyString(), any());
  }

  private record LocalHost(List<ToolBase> tools, Optional<RunBindings.Approvals> approvals)
      implements RunBindings {
    @Override
    public Host host() {
      return Host.LOCAL;
    }

    @Override
    public void register(LeaseExecutionContext context, RunToolRegistry registry) {
      tools.forEach(registry::add);
      assertThat(registry.toolkit().getToolNames())
          .isEqualTo(context.input().capabilities().toolNames());
    }
  }

  private static ToolBase read() {
    return new ToolBase(
        ToolBase.builder()
            .name(AgentToolNames.READ_FILE)
            .description("read file")
            .inputSchema(Map.of("type", "object"))
            .readOnly(true)) {};
  }

  private RunInput readOnly(Set<String> names) {
    var snapshot = input.capabilities().toBuilder().toolNames(names).build();
    return input.toBuilder().capabilities(snapshot).build();
  }

  private RunInput editable() {
    var write = Set.of(AgentToolNames.WRITE_FILE);
    var editable =
        input.capabilities().toBuilder()
            .executionInputs(new ExecutionInputs(List.of(), "UTC", false, List.of()))
            .toolNames(write)
            .askToolNames(write)
            .build();
    return input.toBuilder().capabilities(editable).build();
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
