package com.donts.backend.agent;

import static org.assertj.core.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

import com.donts.backend.agent.application.approval.port.ApprovalStore;
import com.donts.backend.agent.application.memory.port.PersonalMemoryStore;
import com.donts.backend.agent.application.sandbox.cloud.SandboxCommands;
import com.donts.backend.agent.application.sandbox.cloud.SandboxRunArchives;
import com.donts.backend.agent.application.sandbox.cloud.SandboxRuns;
import com.donts.backend.agent.application.sandbox.cloud.WorkspaceCheckpoints;
import com.donts.backend.agent.application.sandbox.cloud.WorkspaceOutputs;
import com.donts.backend.agent.application.sandbox.cloud.dto.SandboxFailure;
import com.donts.backend.agent.application.sandbox.cloud.dto.SandboxRun;
import com.donts.backend.agent.application.sandbox.cloud.port.SandboxAvailability;
import com.donts.backend.agent.application.sandbox.cloud.port.SandboxControl;
import com.donts.backend.agent.application.sandbox.cloud.port.SandboxStore;
import com.donts.backend.agent.application.sandbox.dto.SandboxCommand;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.StreamSink;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.infrastructure.engine.*;
import com.donts.backend.agent.infrastructure.engine.approval.ApprovalResumption;
import com.donts.backend.agent.infrastructure.engine.cloud.AgentScopeEngine;
import com.donts.backend.agent.infrastructure.engine.model.*;
import com.donts.backend.agent.infrastructure.engine.sandbox.*;
import com.donts.backend.agent.infrastructure.sandbox.*;
import com.donts.backend.agent.infrastructure.sandbox.workspace.SandboxSkillProjector;
import com.donts.backend.agent.infrastructure.sandbox.workspace.WorkspaceFiles;
import com.donts.backend.common.error.*;
import com.donts.backend.common.json.JsonUtils;
import com.donts.testing.agent.provider.ModelTestFactory;
import io.agentscope.core.message.*;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.state.*;
import io.agentscope.harness.agent.sandbox.*;
import java.time.*;
import java.util.*;
import java.util.concurrent.atomic.*;
import java.util.function.Supplier;
import org.junit.jupiter.api.Test;
import reactor.core.scheduler.Schedulers;

class SandboxFatalToolTest {
  static java.util.stream.Stream<RuntimeException> fatalErrors() {
    return java.util.stream.Stream.of(
        new SandboxFailure("sandbox_deadline"),
        new BusinessException(ErrorCode.AGENT_BUDGET_EXHAUSTED));
  }

  @org.junit.jupiter.params.ParameterizedTest
  @org.junit.jupiter.params.provider.MethodSource("fatalErrors")
  void actualHarnessMustStopOnAsyncFatalToolsWithoutSavingAFabricatedToolError(
      RuntimeException fatal) throws Exception {
    assertFatalTool(fatal, false);
  }

  @Test
  void actualShellExecuteMustNotConvertUnknownDispatchIntoASavedToolError() throws Exception {
    assertFatalTool(new SandboxFailure("sandbox_command_unknown"), true);
  }

  private void assertFatalTool(RuntimeException fatal, boolean shell) throws Exception {
    var fixture = new UnifiedHarnessTest();
    var runs = mock(SandboxRuns.class);
    var outputs = mock(WorkspaceOutputs.class);
    when(outputs.publishExplicit(any(), any(), any(), any())).thenThrow(fatal);
    var sdk = mock(Sandbox.class);
    when(sdk.exec(any(), anyString(), any()))
        .thenAnswer(
            c -> {
              var context = (io.agentscope.core.agent.RuntimeContext) c.getArgument(0);
              if (shell && context != null && context.get(FencedSandbox.COMMAND) != null) {
                throw new java.io.IOException("response lost");
              }
              return new ExecResult(0, "no\n", "", false);
            });
    var commands = mock(SandboxCommands.class);
    when(commands.begin(any(), any(), any(), any(), any()))
        .thenReturn(SandboxCommand.builder().callId("fatal-call").inputHash("hash").build());
    var transfer = mock(SandboxFileTransfer.class);
    when(transfer.downloadFile(anyString())).thenReturn("ok".getBytes());
    var remote =
        new FencedSandbox(
            sdk,
            fixture.lease,
            SandboxRun.builder()
                .credentialVersion("version")
                .id("sandbox")
                .ownerId("owner")
                .templateId("fixed")
                .deadline(Instant.now().plusSeconds(600))
                .build(),
            runs,
            transfer,
            commands);
    remote = spy(remote);
    doReturn(new byte[1024]).when(remote).checkpoint();
    var session =
        new E2bRunSession(
            remote,
            SandboxRun.builder()
                .credentialVersion("version")
                .id("sandbox")
                .ownerId("owner")
                .build(),
            runs,
            SandboxFixtures.connection());
    var bridge = mock(E2bSessionBridge.class);
    when(bridge.open(fixture.lease)).thenReturn(session);
    var files = mock(WorkspaceFiles.class);
    var workspaceTools = new WorkspaceSandboxTools(outputs, Schedulers.immediate(), mock());
    var execution =
        new SandboxExecution(
            bridge,
            files,
            mock(WorkspaceCheckpoints.class),
            runs,
            mock(SandboxSkillProjector.class),
            mock(SandboxRunArchives.class),
            outputs,
            null,
            workspaceTools,
            null,
            null,
            null,
            null);
    var requests = new AtomicInteger();
    var arguments =
        shell
            ? Map.<String, Object>of("command", "printf hello")
            : Map.<String, Object>of("sandboxPath", "outputs/chart.png");
    var model =
        fixture.model(
            (messages, tools) ->
                requests.incrementAndGet() == 1
                    ? ChatResponse.builder()
                        .content(
                            List.of(
                                ToolUseBlock.builder()
                                    .id("fatal-call")
                                    .name(shell ? "execute" : "publish_output")
                                    .content(JsonUtils.toJson(arguments))
                                    .input(arguments)
                                    .build()))
                        .finishReason("tool_calls")
                        .build()
                    : fixture.text());
    var factory = ModelTestFactory.mockProvider();
    when(factory.createBound(any(), any())).thenReturn(model);
    var state = spy(new InMemoryAgentStateStore());
    var fabricated = new AtomicBoolean();
    var diagnosis = new AtomicReference<String>("");
    org.mockito.stubbing.Answer<Object> record =
        call -> {
          if (call.getArgument(3) instanceof AgentState value
              && value.getContext().stream()
                  .flatMap(m -> m.getContent().stream())
                  .anyMatch(ToolResultBlock.class::isInstance)) {
            fabricated.set(true);
            diagnosis.set(
                value.getContext().stream()
                    .flatMap(m -> m.getContent().stream())
                    .filter(ToolResultBlock.class::isInstance)
                    .map(ToolResultBlock.class::cast)
                    .flatMap(r -> r.getOutput().stream())
                    .filter(TextBlock.class::isInstance)
                    .map(TextBlock.class::cast)
                    .map(TextBlock::getText)
                    .collect(java.util.stream.Collectors.joining(";")));
          }
          return call.callRealMethod();
        };
    doAnswer(record).when(state).save(any(), any(), any(), any(State.class));
    doAnswer(record).when(state).saveIfVersion(any(), any(), any(), any(State.class), anyLong());
    var memory = mock(PersonalMemoryStore.class);
    var authoring =
        mock(
            com.donts.backend.agent.infrastructure.engine.contentedit.DocumentAuthoringTools.class);
    var currentCore = CurrentEngineFixtures.core(fixture.lease, false);
    when(authoring.toolkit(eq(fixture.lease), any(), any(), any(), any(), any()))
        .thenReturn(currentCore);
    var snapshot = CurrentEngineFixtures.snapshot(fixture.lease, true, false);
    RunInput input = fixture.runInput(snapshot);
    var engine =
        new AgentScopeEngine(
            EnginePersistencePorts.builder()
                .personalMemory(memory)
                .fence(fixture.fence)
                .budgets(fixture.budgets)
                .streams(fixture.streams)
                .history(fixture.history)
                .agentBlockingScheduler(Schedulers.immediate())
                .build(),
            ignored -> state,
            factory,
            CurrentEngineFixtures.selections(fixture.lease),
            CurrentEngineFixtures.gate(),
            execution,
            CurrentEngineFixtures.materials(fixture.materialStore, fixture.history),
            new ApprovalResumption(mock(ApprovalStore.class), null),
            CurrentEngineFixtures.cloudTools()
                .toolSearch(CurrentEngineFixtures.toolSearch(fixture.lease))
                .mcpCallTool(CurrentEngineFixtures.mcpCall(fixture.lease))
                .documentAuthoringTools(authoring)
                .diagramRenderTool(CurrentEngineFixtures.diagramRenderTool(fixture.lease))
                .tavilyTools(fixture.tavily)
                .toolBridge(CurrentEngineFixtures.emptyBridge())
                .build());
    StreamSink sink =
        new StreamSink() {
          @Override
          public void accept(String text) {}

          @Override
          public void thinking(String text) {}

          @Override
          public void boundary() {}
        };
    Throwable error =
        catchThrowable(
            () ->
                engine.execute(input, sink, () -> true, CurrentEngineFixtures.completeDelivery()));
    if (!shell) {
      assertThat(
              mockingDetails(outputs).getInvocations().stream()
                  .anyMatch(i -> i.getMethod().getName().equals("publishExplicit")))
          .as(diagnosis.get())
          .isTrue();
    }
    org.junit.jupiter.api.Assertions.assertAll(
        () -> {
          if (shell) {
            assertThat(error)
                .isInstanceOfSatisfying(
                    SandboxFailure.class,
                    e -> assertThat(e.getCode()).isEqualTo("sandbox_command_unknown"));
          } else {
            assertThat(error).isSameAs(fatal);
          }
        },
        () -> assertThat(requests).hasValue(1),
        () -> assertThat(fabricated).isFalse());
  }

  @org.junit.jupiter.params.ParameterizedTest
  @org.junit.jupiter.params.provider.ValueSource(booleans = {false, true})
  void preDispatchCancellationAndAnUnknownReplayAreAlsoLatched(boolean replay) throws Exception {
    var sdk = mock(Sandbox.class);
    var commands = mock(SandboxCommands.class);
    var lease = RunLease.builder().ownerId("owner").build();
    var run =
        SandboxRun.builder()
            .credentialVersion("version")
            .id("sandbox")
            .deadline(Instant.now().plusSeconds(600))
            .build();
    var remote =
        new FencedSandbox(
            sdk, lease, run, mock(SandboxRuns.class), mock(SandboxFileTransfer.class), commands);
    remote.bindCheckpoints(
        mock(com.donts.backend.agent.application.sandbox.cloud.WorkspaceCheckpoints.class));
    when(commands.begin(any(), any(), any(), any(), any()))
        .thenThrow(new SandboxFailure("sandbox_command_unknown"));
    var context =
        io.agentscope.core.agent.RuntimeContext.builder()
            .put(FencedSandbox.COMMAND, "original-call")
            .build();
    Throwable original;
    try {
      if (!replay) {
        Thread.currentThread().interrupt();
      }
      original = catchThrowable(() -> remote.exec(context, "must not dispatch", 10));
    } finally {
      Thread.interrupted();
    }
    assertThat(original)
        .isInstanceOf(
            replay ? SandboxFailure.class : java.util.concurrent.CancellationException.class);
    assertThatThrownBy(remote::throwIfFailed).isSameAs(original);
    verify(sdk, never()).exec(any(), any(), any());
  }

  @Test
  void unknownRunAuthorizationKeepsTheOriginalCommandOutcome() {
    var store = mock(SandboxStore.class);
    var tasks = mock(TaskFence.class);
    when(tasks.fenced(any(), any())).thenAnswer(c -> ((Supplier<?>) c.getArgument(1)).get());
    var lease =
        RunLease.builder()
            .ownerId("owner")
            .taskId("task")
            .runId("run")
            .fencing(1)
            .goalRevision(1)
            .build();
    var run =
        SandboxRun.builder()
            .credentialVersion("version")
            .id("sandbox")
            .ownerId("owner")
            .taskId("task")
            .agentRunId("run")
            .goalRevision(1)
            .fencing(1)
            .deadline(Instant.now().plusSeconds(600))
            .status("unknown")
            .outcome("sandbox_command_unknown")
            .build();
    when(store.find("owner", "sandbox")).thenReturn(Optional.of(run));
    var runs =
        new SandboxRuns(
            tasks,
            store,
            SandboxFixtures.activeIdentity(),
            mock(SandboxAvailability.class),
            mock(SandboxControl.class),
            Clock.systemUTC());
    assertThatThrownBy(() -> runs.authorize(lease, "sandbox"))
        .isInstanceOfSatisfying(
            SandboxFailure.class,
            failure -> assertThat(failure.getCode()).isEqualTo("sandbox_command_unknown"));
  }
}
