package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.execution.dto.DeliveryProgress;
import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.execution.dto.ToolOutcome;
import com.donts.backend.agent.application.execution.port.RunControl;
import com.donts.backend.agent.application.execution.port.ToolDispatchRegistry;
import com.donts.backend.agent.application.mcp.port.ExternalActionStore;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.approval.UserInputTools;
import com.donts.backend.agent.infrastructure.engine.context.ContextCompactionMiddleware;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.observability.LangfuseAgentMiddleware;
import com.donts.backend.agent.infrastructure.sandbox.DemandSandbox;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.event.RequireExternalExecutionEvent;
import io.agentscope.core.message.ContentBlock;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.Toolkit;
import io.agentscope.harness.agent.HarnessAgent;
import io.agentscope.harness.agent.sandbox.SandboxContext;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.BooleanSupplier;
import java.util.function.Function;
import lombok.RequiredArgsConstructor;

/** 仅云端持有的业务、沙箱和外部服务装配，不进入模型循环。 */
@RequiredArgsConstructor
final class CloudRunTools implements RunBindings, RunBindings.Approvals, RunBindings.Sandbox {
  /** 云端任务材料和输出物的读取入口。 */
  private final AgentInitialInputAssembler materials;

  /** 当前运行使用的存储和调度器。 */
  private final EnginePersistencePorts ports;

  /** 由 Spring 注入的云端工具。 */
  private final EngineToolset tools;

  /** 远端沙箱可选。 */
  private final DemandSandbox session;

  /** 外部操作账本仅由云端持有。 */
  private final ExternalActionStore externalActions;

  /** 仅需正式交付时挂接业务成品核验。 */
  private final Function<String, DeliveryProgress> delivery;

  @Override
  public Optional<Function<String, DeliveryProgress>> deliveryCheck() {
    return Optional.ofNullable(delivery);
  }

  @Override
  public Optional<Approvals> approvals() {
    return tools.approvalResumption() != null && tools.approvalHandler() != null
        ? Optional.of(this)
        : Optional.empty();
  }

  @Override
  public Optional<Sandbox> sandbox() {
    return session != null && tools.sandboxExecution() != null
        ? Optional.of(this)
        : Optional.empty();
  }

  @Override
  public Host host() {
    return Host.CLOUD;
  }

  @Override
  public void appendContext(RunInput input, List<Msg> messages, boolean first) {
    materials.append(input, messages, first, session);
  }

  @Override
  public void configure(RuntimeContext context) {
    SandboxContext sandboxContext = SandboxContext.builder().externalSandbox(session).build();
    context.put(SandboxContext.class, sandboxContext);
  }

  @Override
  public void beforeCheckpoint(RunLease lease) {
    tools.sandboxExecution().authorize(lease, session);
  }

  @Override
  public void register(
      LeaseExecutionContext context,
      RunToolRegistry registry,
      AtomicReference<ToolOutcome.AwaitingDecision<?>> bridgedPending,
      AtomicReference<ToolOutcome.OutcomeUnknown<?>> bridgedUnknown) {
    RunInput input = context.input();
    RunLease lease = input.lease();
    RunControl control = context.control();
    CapabilitySnapshot snapshot = input.capabilities();
    for (Toolkit source :
        collectToolSources(lease, control::keepRunning, snapshot, context.visionSupported())) {
      registry.addAvailable(source);
    }
    registry.addDiscovery(
        lease, tools.toolSearch(), tools.agentSkills(), session, ports.agentBlockingScheduler());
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
      registry.add(tools.delegateTasks().tool(lease));
    }
  }

  private List<Toolkit> collectToolSources(
      RunLease lease, BooleanSupplier active, CapabilitySnapshot snapshot, BooleanSupplier vision) {
    List<Toolkit> sources = new java.util.ArrayList<>();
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
    if (tools.mcpCallTool() != null && snapshot.toolNames().contains(AgentToolNames.MCP_CALL)) {
      sources.add(tools.mcpCallTool().toolkit(lease, snapshot.approvalMode(), externalActions));
    }
    if (tools.tavilyTools() != null) {
      sources.add(tools.tavilyTools().toolkit(lease, active));
    }
    return sources;
  }

  @Override
  public Optional<ToolDispatchRegistry> dispatcher() {
    return Optional.ofNullable(tools.toolDispatcher());
  }

  @Override
  public void checkHealthy() {
    session.throwIfFailed();
  }

  @Override
  public List<ContentBlock> receipts(
      RunLease lease, List<ToolUseBlock> calls, List<AgentTool> registered) {
    return ports.fence().fenced(lease, () -> tools.approvalResumption().resolve(lease, calls));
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
  public HarnessAgent harness(
      LeaseExecutionContext context,
      SelectedTaskModel model,
      Toolkit toolkit,
      TaskExecutionMiddleware execution,
      ContextCompactionMiddleware compaction,
      LangfuseAgentMiddleware tracing) {
    RunLease lease = context.input().lease();
    CapabilitySnapshot snapshot = context.input().capabilities();
    RunControl control = context.control();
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
}
