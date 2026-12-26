package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.execution.dto.ToolOutcome;
import com.donts.backend.agent.application.execution.port.RunControl;
import com.donts.backend.agent.application.execution.port.ToolDispatchRegistry;
import com.donts.backend.agent.application.mcp.port.ExternalActionStore;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.approval.UserInputTools;
import com.donts.backend.agent.infrastructure.engine.context.ContextCompactionMiddleware;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.observability.LangfuseAgentMiddleware;
import com.donts.backend.agent.infrastructure.engine.skill.SkillToolHandler;
import com.donts.backend.agent.infrastructure.sandbox.DemandSandbox;
import io.agentscope.core.event.RequireExternalExecutionEvent;
import io.agentscope.core.message.Msg;
import io.agentscope.core.state.AgentStateStore;
import io.agentscope.core.tool.Toolkit;
import io.agentscope.harness.agent.HarnessAgent;
import java.util.List;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.BooleanSupplier;
import java.util.function.Consumer;
import lombok.RequiredArgsConstructor;

/** 仅云端持有的业务、沙箱和外部服务装配，不进入模型循环。 */
@RequiredArgsConstructor
final class CloudRunTools implements RunBindings {
  /** 本次运行的上下文。 */
  private final LeaseExecutionContext context;

  /** 当前运行使用的存储和调度器。 */
  private final EnginePersistencePorts ports;

  /** 由 Spring 注入的云端工具。 */
  private final EngineToolset tools;

  /** 远端沙箱可选。 */
  private final DemandSandbox session;

  /** 外部操作账本仅由云端持有。 */
  private final ExternalActionStore externalActions;

  @Override
  public void register(
      RunToolRegistry registry,
      SelectedTaskModel model,
      AtomicReference<ToolOutcome.AwaitingDecision<?>> bridgedPending,
      AtomicReference<ToolOutcome.OutcomeUnknown<?>> bridgedUnknown) {
    RunInput input = context.input();
    RunLease lease = input.lease();
    RunControl control = context.control();
    CapabilitySnapshot snapshot = input.capabilities();
    for (Toolkit source : collectToolSources(lease, control::keepRunning, snapshot, session)) {
      registry.addAvailable(source);
    }
    if (snapshot.toolNames().contains(AgentToolNames.LOAD_SKILL)) {
      if (tools.agentSkills() == null) {
        throw new IllegalStateException("AgentSkills unavailable for task with frozen skills");
      }
      SkillToolHandler skillTool =
          new SkillToolHandler(
              tools.agentSkills(),
              lease,
              snapshot.skills(),
              snapshot.sandboxEnabled(),
              session,
              ports.agentBlockingScheduler());
      registry.add(skillTool);
    }
    if (snapshot.toolNames().contains(UserInputTools.ASK_USER)) {
      if (tools.userInputTools() == null) {
        throw new IllegalStateException("UserInputTools unavailable");
      }
      Toolkit userInput = tools.userInputTools().toolkit(lease);
      registry.add(userInput.getTool(UserInputTools.ASK_USER));
    }
    // 将统一应用层 ToolDispatcher 管理的全部工具（如 search / read_ref / memory）桥接注册到工具箱。
    if (tools.toolBridge() != null) {
      Toolkit dispatched = new Toolkit();
      tools
          .toolBridge()
          .attach(dispatched, lease, snapshot, control, session, bridgedPending, bridgedUnknown);
      registry.addDispatched(dispatched);
    }
    if (snapshot.toolNames().contains(AgentToolNames.DELEGATE_TASKS)) {
      SelectedTaskModel childModel = model.forDelegation();
      ModelExecutionOptions childOptions =
          input.policy() == null
              ? ModelExecutionOptions.defaults()
              : input.policy().initialOptions();
      BooleanSupplier delegateVision = resolvedVisionSupported();
      registry.add(
          tools
              .delegateTasks()
              .tool(lease, snapshot, control, childModel, childOptions, delegateVision));
    }
  }

  private List<Toolkit> collectToolSources(
      RunLease lease, BooleanSupplier active, CapabilitySnapshot snapshot, DemandSandbox session) {
    List<Toolkit> sources = new java.util.ArrayList<>();
    BooleanSupplier vision = resolvedVisionSupported();
    if (tools.documentAuthoringTools() != null) {
      sources.add(
          tools
              .documentAuthoringTools()
              .toolkit(
                  lease,
                  active,
                  snapshot.approvalMode(),
                  snapshot.documentDraft(),
                  session,
                  vision));
    }
    if (tools.diagramRenderTool() != null
        && snapshot.toolNames().contains(AgentToolNames.RENDER_DIAGRAM)) {
      sources.add(tools.diagramRenderTool().toolkit(lease, active, session, vision));
    }
    if (tools.toolSearch() != null && snapshot.toolNames().contains(AgentToolNames.TOOL_SEARCH)) {
      sources.add(tools.toolSearch().toolkit(lease, snapshot.toolNames(), snapshot.readOnly()));
    }
    if (tools.mcpCallTool() != null && snapshot.toolNames().contains(AgentToolNames.MCP_CALL)) {
      sources.add(tools.mcpCallTool().toolkit(lease, snapshot.approvalMode(), externalActions));
    }
    if (tools.tavilyTools() != null) {
      sources.add(tools.tavilyTools().toolkit(lease, active));
    }
    return sources;
  }

  private BooleanSupplier resolvedVisionSupported() {
    return context.visionSupported() == null ? () -> false : context.visionSupported();
  }

  @Override
  public ToolDispatchRegistry dispatcher() {
    return tools.toolDispatcher();
  }

  @Override
  public void checkHealthy() {
    if (session != null) {
      session.throwIfFailed();
    }
  }

  @Override
  public List<Msg> resume(
      RunLease lease, AgentStateStore state, List<Msg> fallback, Consumer<List<Msg>> onRestore) {
    return tools.approvalResumption().input(lease, state, fallback, onRestore);
  }

  @Override
  public void external(
      RequireExternalExecutionEvent event,
      RunLease lease,
      AtomicReference<EngineRunResult> paused,
      AtomicBoolean resolved) {
    tools.approvalHandler().handleExternalExecution(event, lease, paused, resolved);
  }

  @Override
  public HarnessAgent openHarness(
      SelectedTaskModel model,
      Toolkit toolkit,
      TaskExecutionMiddleware execution,
      ContextCompactionMiddleware compaction,
      LangfuseAgentMiddleware tracing) {
    RunLease lease = context.input().lease();
    CapabilitySnapshot snapshot = context.input().capabilities();
    RunControl control = context.control();
    if (session != null) {
      return tools
          .sandboxExecution()
          .harness(
              model,
              context.guarded(),
              toolkit,
              execution,
              compaction,
              tracing,
              lease,
              session,
              control::keepRunning,
              snapshot);
    }
    return HarnessFactory.agent(
        model, context.guarded(), toolkit, execution, compaction, tracing, snapshot);
  }
}
