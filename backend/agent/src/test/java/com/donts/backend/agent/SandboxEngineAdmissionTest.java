package com.donts.backend.agent;

import static org.assertj.core.api.Assertions.*;
import static org.mockito.Mockito.*;

import com.donts.backend.agent.application.approval.port.ApprovalStore;
import com.donts.backend.agent.application.conversation.cloud.port.ConversationStore;
import com.donts.backend.agent.application.conversation.cloud.port.SearchHandleIndex;
import com.donts.backend.agent.application.execution.cloud.tool.ToolDispatcher;
import com.donts.backend.agent.application.execution.dto.DeliveryProgress;
import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.memory.port.PersonalMemoryStore;
import com.donts.backend.agent.application.sandbox.cloud.SandboxRunArchives;
import com.donts.backend.agent.application.sandbox.cloud.SandboxRuns;
import com.donts.backend.agent.application.sandbox.cloud.WorkspaceCheckpoints;
import com.donts.backend.agent.application.sandbox.cloud.dto.SandboxFailure;
import com.donts.backend.agent.application.sandbox.dto.ExecutionInputs;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.port.StreamSink;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.domain.task.model.DeliveryVerdict;
import com.donts.backend.agent.infrastructure.engine.*;
import com.donts.backend.agent.infrastructure.engine.approval.ApprovalResumption;
import com.donts.backend.agent.infrastructure.engine.cloud.AgentScopeEngine;
import com.donts.backend.agent.infrastructure.engine.cloud.AgentScopeToolBridge;
import com.donts.backend.agent.infrastructure.engine.model.*;
import com.donts.backend.agent.infrastructure.engine.model.provider.AgentModelFactory;
import com.donts.backend.agent.infrastructure.engine.research.UnifiedReadRefTool;
import com.donts.backend.agent.infrastructure.engine.research.UnifiedSearchTool;
import com.donts.backend.agent.infrastructure.engine.sandbox.*;
import com.donts.backend.agent.infrastructure.sandbox.*;
import com.donts.backend.agent.infrastructure.sandbox.workspace.SandboxSkillProjector;
import com.donts.backend.agent.infrastructure.sandbox.workspace.WorkspaceFiles;
import com.donts.backend.capture.api.CaptureSearchApi;
import com.donts.testing.agent.provider.ModelTestFactory;
import io.agentscope.core.message.*;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.state.InMemoryAgentStateStore;
import java.nio.file.Path;
import java.util.*;
import java.util.function.Function;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.ObjectProvider;
import reactor.core.scheduler.Schedulers;

class SandboxEngineAdmissionTest {
  private static StreamSink noopSink() {
    return new StreamSink() {
      @Override
      public void accept(String text) {}

      @Override
      public void thinking(String text) {}

      @Override
      public void boundary() {}
    };
  }

  @SuppressWarnings("unchecked")
  private static AgentScopeEngine createEngine(
      UnifiedHarnessTest fixture,
      PersonalMemoryStore memory,
      AgentModelFactory models,
      SandboxExecution sandbox) {
    var references =
        mock(com.donts.backend.agent.application.conversation.cloud.OpenReference.class);
    ObjectProvider<CaptureSearchApi> captureSearch = mock(ObjectProvider.class);
    var approvals = mock(ApprovalStore.class);
    var handlers =
        new java.util.ArrayList<
            com.donts.backend.agent.application.execution.tool.ToolHandler<?, ?>>();
    handlers.add(
        new UnifiedSearchTool(
            fixture.search, captureSearch, references, mock(SearchHandleIndex.class)));
    handlers.add(
        new UnifiedReadRefTool(
            references, fixture.materials, fixture.materialStore, mock(ConversationStore.class)));
    handlers.addAll(UnifiedHarnessTest.systemToolHandlers(fixture.approvals));
    var dispatcher =
        new ToolDispatcher(
            handlers, fixture.budgets, fixture.history, null, null, java.time.Clock.systemUTC());
    var bridge = new AgentScopeToolBridge(dispatcher, Schedulers.immediate());
    return new AgentScopeEngine(
        EnginePersistencePorts.builder()
            .personalMemory(memory)
            .fence(fixture.fence)
            .budgets(fixture.budgets)
            .streams(fixture.streams)
            .history(fixture.history)
            .agentBlockingScheduler(Schedulers.immediate())
            .build(),
        ignored -> new InMemoryAgentStateStore(),
        models,
        selections(),
        new com.donts.backend.agent.infrastructure.engine.model.AgentModelGate(),
        sandbox,
        CurrentEngineFixtures.materials(fixture.materialStore, fixture.history),
        new ApprovalResumption(approvals, null),
        CurrentEngineFixtures.cloudTools()
            .toolSearch(fixture.toolSearch)
            .mcpCallTool(fixture.mcpCall)
            .documentAuthoringTools(fixture.authoringTools)
            .diagramRenderTool(fixture.diagramRenderTool)
            .tavilyTools(fixture.tavily)
            .toolBridge(bridge)
            .build());
  }

  @Test
  void existingHostWorkspaceDoesNotStartSandboxDuringHarnessConstruction(@TempDir Path workspace) {
    String previous = System.getProperty("agentscope.workspace");
    try {
      System.setProperty("agentscope.workspace", workspace.toString());
      remoteEnvironmentIsRequestedOnlyWhenTheModelUsesExecutionTools(false);
      remoteEnvironmentIsRequestedOnlyWhenTheModelUsesExecutionTools(true);
    } finally {
      if (previous == null) {
        System.clearProperty("agentscope.workspace");
      } else {
        System.setProperty("agentscope.workspace", previous);
      }
    }
  }

  @ParameterizedTest
  @ValueSource(booleans = {false, true})
  void remoteEnvironmentIsRequestedOnlyWhenTheModelUsesExecutionTools(boolean execute) {
    var fixture = new UnifiedHarnessTest();
    var bridge = mock(E2bSessionBridge.class);
    when(bridge.open(fixture.lease)).thenThrow(new SandboxFailure("sandbox_unavailable"));
    var projector = mock(SandboxSkillProjector.class);
    var files = mock(WorkspaceFiles.class);
    when(files.inputs(fixture.lease))
        .thenReturn(new ExecutionInputs(List.of("00000000-0000-4000-8000-000000000001")));
    var sandbox =
        new SandboxExecution(
            bridge,
            files,
            mock(WorkspaceCheckpoints.class),
            mock(SandboxRuns.class),
            projector,
            mock(SandboxRunArchives.class),
            null,
            null,
            new WorkspaceSandboxTools(mock(), Schedulers.immediate(), mock()),
            null,
            null,
            null,
            null);
    Set<String> frozenNames = new HashSet<>(UnifiedHarnessTest.EXPECTED);
    frozenNames.addAll(AgentToolNames.SANDBOX_NAMES);
    var modelCalls = new java.util.concurrent.atomic.AtomicInteger();
    var models = ModelTestFactory.mockProvider();
    when(models.createBound(any(), any()))
        .thenReturn(
            fixture.model(
                (messages, tools) -> {
                  modelCalls.incrementAndGet();
                  assertThat(com.donts.backend.common.json.JsonUtils.toJson(messages))
                      .contains("00000000-0000-4000-8000-000000000001")
                      .contains("已选择的执行材料");
                  for (var message : messages) {
                    if (message.getRole() == MsgRole.TOOL) {
                      throw new AssertionError(
                          "Unexpected continuation after execution failure: "
                              + com.donts.backend.common.json.JsonUtils.toJson(message));
                    }
                  }
                  assertThat(tools)
                      .extracting(tool -> tool.getName())
                      .isSorted()
                      .containsExactlyInAnyOrderElementsOf(
                          CurrentEngineFixtures.initialTools(frozenNames));
                  return ChatResponse.builder()
                      .content(
                          List.of(
                              execute
                                  ? ToolUseBlock.builder()
                                      .id("run")
                                      .name("execute")
                                      .content("{\"command\":\"true\"}")
                                      .input(Map.of("command", "true"))
                                      .build()
                                  : TextBlock.builder().text("直接回答").build()))
                      .finishReason(execute ? "tool_calls" : "stop")
                      .build();
                }));
    var memory = mock(PersonalMemoryStore.class);
    var snapshot =
        CapabilitySnapshot.builder()
            .schemaVersion(CapabilitySnapshot.CURRENT_SCHEMA_VERSION)
            .taskId("task")
            .admissionGoalRevision(1)
            .toolNames(frozenNames)
            .askToolNames(AgentToolNames.approvalsFor(frozenNames))
            .artifactKinds(
                Set.copyOf(
                    com.donts.backend.agent.application.content.artifact.dto.ArtifactKind.CODES))
            .mcpScopes(
                List.of(
                    new com.donts.backend.agent.application.mcp.dto.McpScope(
                        "c", "c", "t", "hash", "g")))
            .skills(List.of())
            .sandboxEnabled(true)
            .executionInputs(files.inputs(fixture.lease))
            .build();
    RunInput input = fixture.runInput(snapshot);
    var engine = createEngine(fixture, memory, models, sandbox);
    if (execute) {
      assertThatThrownBy(
              () ->
                  engine.execute(
                      input, noopSink(), () -> true, CurrentEngineFixtures.completeDelivery()))
          .isInstanceOf(SandboxFailure.class)
          .hasMessage("sandbox_unavailable");
      verify(bridge).open(fixture.lease);
    } else {
      EngineRunResult result =
          engine.execute(input, noopSink(), () -> true, CurrentEngineFixtures.completeDelivery());
      assertThat(((EngineRunResult.Completed) result).candidateAnswer()).isEqualTo("直接回答");
      verifyNoInteractions(bridge);
    }
    assertThat(modelCalls.get()).isEqualTo(1);
  }

  @Test
  void approvalCorrectionGetsOneAttempt() {
    var fixture = new UnifiedHarnessTest();
    var bridge = mock(E2bSessionBridge.class);
    when(bridge.open(fixture.lease)).thenThrow(new SandboxFailure("sandbox_unavailable"));
    var files = mock(WorkspaceFiles.class);
    when(files.inputs(fixture.lease))
        .thenReturn(new ExecutionInputs(List.of("00000000-0000-4000-8000-000000000001")));
    var sandbox =
        new SandboxExecution(
            bridge,
            files,
            mock(WorkspaceCheckpoints.class),
            mock(SandboxRuns.class),
            mock(SandboxSkillProjector.class),
            mock(SandboxRunArchives.class),
            null,
            null,
            new WorkspaceSandboxTools(mock(), Schedulers.immediate(), mock()),
            null,
            null,
            null,
            null);
    var modelCalls = new java.util.concurrent.atomic.AtomicInteger();
    var models = ModelTestFactory.mockProvider();
    when(models.createBound(any(), any()))
        .thenReturn(
            fixture.model(
                (messages, tools) -> {
                  modelCalls.incrementAndGet();
                  return ChatResponse.builder()
                      .content(List.of(TextBlock.builder().text("解释").build()))
                      .finishReason("stop")
                      .build();
                }));
    var memory = mock(PersonalMemoryStore.class);
    Set<String> frozenNames = new HashSet<>(UnifiedHarnessTest.EXPECTED);
    frozenNames.addAll(AgentToolNames.SANDBOX_NAMES);
    var snapshot =
        CapabilitySnapshot.builder()
            .schemaVersion(CapabilitySnapshot.CURRENT_SCHEMA_VERSION)
            .taskId("task")
            .admissionGoalRevision(1)
            .toolNames(frozenNames)
            .askToolNames(AgentToolNames.approvalsFor(frozenNames))
            .artifactKinds(
                Set.copyOf(
                    com.donts.backend.agent.application.content.artifact.dto.ArtifactKind.CODES))
            .mcpScopes(
                List.of(
                    new com.donts.backend.agent.application.mcp.dto.McpScope(
                        "c", "c", "t", "hash", "g")))
            .skills(List.of())
            .sandboxEnabled(true)
            .executionInputs(files.inputs(fixture.lease))
            .build();
    RunInput input = fixture.runInput(snapshot);
    var engine = createEngine(fixture, memory, models, sandbox);
    var checks = new java.util.concurrent.atomic.AtomicInteger();
    Function<String, DeliveryProgress> deliveryCheck =
        answer ->
            checks.getAndIncrement() == 0
                ? new DeliveryProgress(DeliveryVerdict.NEEDS_WORK, "请提交修改。", null, false)
                : new DeliveryProgress(DeliveryVerdict.COMPLETE, null, null, false);
    EngineRunResult result = engine.execute(input, noopSink(), () -> true, deliveryCheck);
    assertThat(result).isInstanceOf(EngineRunResult.Completed.class);
    assertThat(modelCalls.get()).isEqualTo(2);
    verify(fixture.streams, times(1)).retryAnswer(fixture.lease);
  }

  private static com.donts.backend.agent.application.model.cloud.TaskModelSelections selections() {
    var selections =
        mock(com.donts.backend.agent.application.model.cloud.TaskModelSelections.class);
    when(selections.beginRequest(
            org.mockito.ArgumentMatchers.any(),
            org.mockito.ArgumentMatchers.anyString(),
            org.mockito.ArgumentMatchers.anyBoolean()))
        .thenAnswer(
            invocation ->
                com.donts.backend.agent.application.model.dto.ModelRequestBinding.builder()
                    .ownerId("owner")
                    .requestId(invocation.getArgument(1))
                    .model(
                        new com.donts.backend.agent.application.model.dto.ModelView(
                            "m", "model", "v", true, "responses"))
                    .options(
                        com.donts.backend.agent.application.model.dto.ModelExecutionOptions
                            .defaults())
                    .remaining(
                        new com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining(
                            600000, 128))
                    .dispatchAllowed(true)
                    .build());
    return selections;
  }
}
