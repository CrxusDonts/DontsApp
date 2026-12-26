package com.donts.backend.agent.infrastructure.engine;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.execution.port.ExecutionHistoryStore;
import com.donts.backend.agent.application.execution.port.RunControl;
import com.donts.backend.agent.application.sandbox.dto.ExecutionInputs;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.ExecutionPolicySnapshot;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.AnswerControl;
import com.donts.backend.agent.application.task.port.StreamSink;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.domain.task.model.ApprovalMode;
import com.donts.backend.agent.infrastructure.engine.approval.ApprovalResumption;
import com.donts.backend.agent.infrastructure.engine.approval.UserInputTools;
import com.donts.backend.agent.infrastructure.engine.checkpoint.FencedAgentStateStore;
import com.donts.backend.agent.infrastructure.engine.contentedit.DiagramRenderTool;
import com.donts.backend.agent.infrastructure.engine.contentedit.DocumentAuthoringTools;
import com.donts.backend.agent.infrastructure.engine.delegation.cloud.DelegateTasksTool;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.agent.infrastructure.engine.sandbox.SandboxExecution;
import com.donts.backend.agent.infrastructure.sandbox.DemandSandbox;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.Toolkit;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.function.BooleanSupplier;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.ArgumentCaptor;
import reactor.core.scheduler.Schedulers;

class LeaseStreamVisionTest {
  @ParameterizedTest
  @ValueSource(booleans = {true, false})
  void documentAndDiagramUseTheSameModelVisionCapability(boolean supportsVision) {
    RunLease lease =
        RunLease.builder()
            .ownerId("owner")
            .taskId("task-1")
            .conversationId("conv-1")
            .runId("run-1")
            .goalRevision(1)
            .fencing(1)
            .build();
    Set<String> toolNames = new HashSet<>(AgentToolNames.MANDATORY_CORE_NAMES);
    toolNames.addAll(AgentToolNames.SANDBOX_NAMES);
    toolNames.add(AgentToolNames.RENDER_DIAGRAM);
    toolNames.add(AgentToolNames.DELEGATE_TASKS);
    CapabilitySnapshot snapshot =
        CapabilitySnapshot.builder()
            .schemaVersion(CapabilitySnapshot.CURRENT_SCHEMA_VERSION)
            .taskId("task-1")
            .admissionGoalRevision(1)
            .toolNames(toolNames)
            .askToolNames(AgentToolNames.approvalsFor(toolNames))
            .artifactKinds(Set.of())
            .mcpScopes(List.of())
            .sandboxEnabled(true)
            .executionInputs(ExecutionInputs.empty())
            .approvalMode(ApprovalMode.DEFAULT)
            .skills(List.of())
            .build();
    var policy =
        ExecutionPolicySnapshot.builder().ownerId(lease.ownerId()).taskId(lease.taskId()).build();
    RunInput input =
        RunInput.builder().lease(lease).goal("test").capabilities(snapshot).policy(policy).build();

    DocumentAuthoringTools docTools = mock(DocumentAuthoringTools.class);
    when(docTools.toolkit(any(), any(), any(), any(), any(), any())).thenReturn(new Toolkit());
    DiagramRenderTool diagramTools = mock(DiagramRenderTool.class);
    when(diagramTools.toolkit(any(), any(), any(), any())).thenReturn(new Toolkit());
    DelegateTasksTool delegateTools = mock(DelegateTasksTool.class);
    AgentTool delegateTool = mock(AgentTool.class);
    when(delegateTool.getName()).thenReturn(AgentToolNames.DELEGATE_TASKS);
    when(delegateTools.tool(any())).thenReturn(delegateTool);
    UserInputTools userInputTools = mock(UserInputTools.class);
    Toolkit userInputToolkit = new Toolkit();
    AgentTool askTool = mock(AgentTool.class);
    when(askTool.getName()).thenReturn(UserInputTools.ASK_USER);
    userInputToolkit.registerAgentTool(askTool);
    when(userInputTools.toolkit(any())).thenReturn(userInputToolkit);

    LeaseExecutionContext context =
        LeaseExecutionContext.builder().input(input).stream(mock(StreamSink.class))
            .control(mock(RunControl.class))
            .guarded(mock(FencedAgentStateStore.class))
            .sandbox(java.util.Optional.empty())
            .visionSupported(() -> supportsVision)
            .build();
    EnginePersistencePorts ports =
        EnginePersistencePorts.builder()
            .fence(mock(TaskFence.class))
            .budgets(mock(TaskBudgetStore.class))
            .history(mock(ExecutionHistoryStore.class))
            .streams(mock(AnswerControl.class))
            .agentBlockingScheduler(Schedulers.immediate())
            .tracer(AgentTracer.noop())
            .build();
    EngineToolset tools =
        EngineToolset.builder()
            .documentAuthoringTools(docTools)
            .toolSearch(ToolSearch.local(Schedulers.immediate()))
            .diagramRenderTool(diagramTools)
            .approvalResumption(mock(ApprovalResumption.class))
            .sandboxExecution(mock(SandboxExecution.class))
            .userInputTools(userInputTools)
            .delegateTasks(delegateTools)
            .build();

    var bindings =
        new CloudRunTools(
            mock(AgentInitialInputAssembler.class),
            ports,
            tools,
            mock(DemandSandbox.class),
            null,
            null);
    bindings.register(context, new RunToolRegistry(snapshot), ignored -> {});

    ArgumentCaptor<BooleanSupplier> docVision = ArgumentCaptor.forClass(BooleanSupplier.class);
    verify(docTools).toolkit(eq(lease), any(), any(), any(), any(), docVision.capture());
    assertThat(docVision.getValue().getAsBoolean()).isEqualTo(supportsVision);

    ArgumentCaptor<BooleanSupplier> diagramVision = ArgumentCaptor.forClass(BooleanSupplier.class);
    verify(diagramTools).toolkit(eq(lease), any(), any(), diagramVision.capture());
    assertThat(diagramVision.getValue().getAsBoolean()).isEqualTo(supportsVision);

    // 后台分工有独立的请求绑定，领取时再从原会话查询视觉能力。
    verify(delegateTools).tool(lease);
  }
}
