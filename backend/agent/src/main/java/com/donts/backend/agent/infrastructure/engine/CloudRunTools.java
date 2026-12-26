package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.execution.dto.ToolOutcome;
import com.donts.backend.agent.application.execution.port.RunControl;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.approval.UserInputTools;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.skill.SkillToolHandler;
import com.donts.backend.agent.infrastructure.sandbox.DemandSandbox;
import io.agentscope.core.tool.Toolkit;
import java.util.List;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.BooleanSupplier;
import lombok.RequiredArgsConstructor;

/** 仅云端持有的业务、沙箱和外部服务装配，不进入模型循环。 */
@RequiredArgsConstructor
final class CloudRunTools {
  /** 本次运行的上下文。 */
  private final LeaseExecutionContext context;

  /** 当前运行使用的存储和调度器。 */
  private final EnginePersistencePorts ports;

  /** 由 Spring 注入的云端工具。 */
  private final EngineToolset tools;

  void register(
      RunToolRegistry registry,
      SelectedTaskModel model,
      AtomicReference<ToolOutcome.AwaitingDecision<?>> bridgedPending,
      AtomicReference<ToolOutcome.OutcomeUnknown<?>> bridgedUnknown) {
    RunInput input = context.input();
    RunLease lease = input.lease();
    RunControl control = context.control();
    CapabilitySnapshot snapshot = input.capabilities();
    DemandSandbox session = context.session();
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
      sources.add(
          tools.mcpCallTool().toolkit(lease, snapshot.approvalMode(), ports.externalActions()));
    }
    if (tools.tavilyTools() != null) {
      sources.add(tools.tavilyTools().toolkit(lease, active));
    }
    return sources;
  }

  private BooleanSupplier resolvedVisionSupported() {
    return context.visionSupported() == null ? () -> false : context.visionSupported();
  }
}
