package com.donts.backend.desktop;

import com.donts.backend.agent.application.capability.TaskToolCatalog;
import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.execution.dto.ToolOutcome;
import com.donts.backend.agent.application.model.port.ModelAccess;
import com.donts.backend.agent.application.sandbox.dto.ExecutionInputs;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.ExecutionPolicySnapshot;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.AgentScopeLoop;
import com.donts.backend.agent.infrastructure.engine.EnginePersistencePorts;
import com.donts.backend.agent.infrastructure.engine.HarnessFactory;
import com.donts.backend.agent.infrastructure.engine.HistoryMessages;
import com.donts.backend.agent.infrastructure.engine.LeaseExecutionContext;
import com.donts.backend.agent.infrastructure.engine.RunBindings;
import com.donts.backend.agent.infrastructure.engine.RunToolRegistry;
import com.donts.backend.agent.infrastructure.engine.TaskExecutionMiddleware;
import com.donts.backend.agent.infrastructure.engine.ToolSearch;
import com.donts.backend.agent.infrastructure.engine.checkpoint.CheckpointInput;
import com.donts.backend.agent.infrastructure.engine.checkpoint.FencedAgentStateStore;
import com.donts.backend.agent.infrastructure.engine.context.ContextCompactionMiddleware;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelFactory;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.agent.infrastructure.engine.observability.LangfuseAgentMiddleware;
import com.donts.backend.agent.infrastructure.engine.prompt.AgentPrompt;
import com.donts.backend.agent.infrastructure.execution.task.AgentModelGate;
import com.donts.backend.desktop.mcp.DesktopMcp;
import com.donts.backend.desktop.workspace.WorkspaceApproval;
import com.donts.backend.desktop.workspace.WorkspaceTools;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.event.RequireExternalExecutionEvent;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.state.AgentStateStore;
import io.agentscope.core.state.InMemoryAgentStateStore;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.Toolkit;
import io.agentscope.harness.agent.HarnessAgent;
import java.nio.file.Path;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.Consumer;
import java.util.function.Function;
import java.util.stream.Collectors;
import lombok.Builder;
import lombok.RequiredArgsConstructor;
import reactor.core.scheduler.Schedulers;

/** 桌面只提供运行依赖。模型传输、工具派发顺序、压缩、重试与流处理复用云端同一个循环。 */
@RequiredArgsConstructor
final class DesktopEngine {
  /** 每轮独立构造授权模型，测试在这个边界替换供应商。 */
  private final Function<ModelAccess, AgentModelFactory> factories;

  /** 进程级模型并发上限。 */
  private final AgentModelGate gate = new AgentModelGate();

  /** 本机仅使用随应用发布的技能包。 */
  private final DesktopSkills skills = new DesktopSkills();

  DesktopEngine() {
    this(access -> new AgentModelFactory(access, null));
  }

  String execute(
      LocalRun run,
      Conversation conversation,
      Path root,
      String key,
      DesktopMemory.Session memory,
      DesktopMcp.Session mcp) {
    RunLease lease = run.lease();
    Conversation.Input request = conversation.last().input();
    List<AgentTool> tools =
        new ArrayList<>(workspaceTools(run, root, request, conversation.root()));
    tools.addAll(memory.tools());
    if (mcp != null) {
      tools.add(mcp.tool());
    }
    CapabilitySnapshot snapshot = capabilities(lease, tools);
    LocalModels models = new LocalModels(run, snapshot, request, key);
    SelectedTaskModel selected = new SelectedTaskModel(models, factories.apply(models), lease);
    selected.setKeepRunning(run::keepRunning);
    selected.setModelGate(gate);
    selected.setTracer(AgentTracer.noop());
    tools.add(
        DesktopDelegation.tool(run, models, snapshot, selected, conversation.root(), run::child));
    RunInput input = input(lease, snapshot, conversation);
    FencedAgentStateStore state =
        new FencedAgentStateStore(new InMemoryAgentStateStore(), run, lease);
    LeaseExecutionContext context =
        LeaseExecutionContext.builder().input(input).stream(run)
            .control(run)
            .guarded(state)
            .visionSupported(() -> models.supportsVision(lease))
            .build();
    EnginePersistencePorts ports =
        EnginePersistencePorts.builder()
            .fence(run)
            .budgets(models)
            .history(run)
            .streams(run)
            .personalMemory(memory)
            .agentBlockingScheduler(Schedulers.boundedElastic())
            .tracer(AgentTracer.noop())
            .build();
    List<Msg> messages = new ArrayList<>();
    HistoryMessages.append(messages, input.history(), AgentPrompt.DESKTOP_HISTORY_RECAP);
    Msg goal = Msg.builder().role(MsgRole.USER).textContent(input.goal()).build();
    messages.add(goal);
    RuntimeContext runtime =
        RuntimeContext.builder().userId(lease.ownerId()).sessionId(lease.runId()).build();
    Bindings bindings =
        Bindings.builder()
            .tools(List.copyOf(tools))
            .snapshot(snapshot)
            .state(state)
            .lease(lease)
            .skills(skills)
            .search(ToolSearch.desktop(mcp, Schedulers.boundedElastic()))
            .build();
    AgentScopeLoop loop = new AgentScopeLoop(context, ports, bindings);
    EngineRunResult result = loop.execute(selected, messages, runtime, null);
    if (result instanceof EngineRunResult.Completed(String answer, _)
        && answer != null
        && !answer.isBlank()) {
      return answer;
    }
    throw new DesktopFailure(DesktopFailure.MODEL);
  }

  private static List<AgentTool> workspaceTools(
      LocalRun run, Path root, Conversation.Input request, Conversation.Grant grant) {
    if (root == null) {
      return List.of();
    }
    WorkspaceApproval approval = "read".equals(request.access()) ? null : run;
    WorkspaceTools workspace =
        new WorkspaceTools(root, run::keepRunning, approval, run.getCommandMode());
    if (!workspace.matchesRoot(grant.identity())) {
      throw new DesktopFailure(DesktopFailure.UNAVAILABLE);
    }
    return workspace.tools();
  }

  private static RunInput input(
      RunLease lease, CapabilitySnapshot snapshot, Conversation conversation) {
    Conversation.Input request = conversation.last().input();
    ExecutionPolicySnapshot policy =
        ExecutionPolicySnapshot.builder()
            .ownerId(lease.ownerId())
            .taskId(lease.taskId())
            .modelId(request.model())
            .modelVersion(request.operationId())
            .initialOptions(LocalModels.OPTIONS)
            .build();
    return RunInput.builder()
        .goal(request.text())
        .modelId(request.model())
        .modelVersion(request.operationId())
        .history(conversation.history())
        .lease(lease)
        .capabilities(snapshot)
        .policy(policy)
        .build();
  }

  private CapabilitySnapshot capabilities(RunLease lease, List<AgentTool> tools) {
    Set<String> admitted =
        tools.stream().map(AgentTool::getName).collect(Collectors.toCollection(HashSet::new));
    admitted.add(AgentToolNames.DELEGATE_TASKS);
    admitted.add(AgentToolNames.TOOL_SEARCH);
    admitted.add(AgentToolNames.LOAD_SKILL);
    admitted.add(AgentToolNames.SHOW_INTERACTIVE);
    Set<String> approvals = TaskToolCatalog.desktopApprovals(admitted);
    ExecutionInputs inputs =
        new ExecutionInputs(
            List.of(),
            ZoneId.systemDefault().getId(),
            TaskToolCatalog.desktopQueryOnly(admitted),
            List.of());
    return CapabilitySnapshot.builder()
        .schemaVersion(CapabilitySnapshot.CURRENT_SCHEMA_VERSION)
        .taskId(lease.taskId())
        .admissionGoalRevision(lease.goalRevision())
        .toolNames(admitted)
        .skills(skills.frozen())
        .askToolNames(approvals)
        .artifactKinds(Set.of())
        .mcpScopes(List.of())
        .executionInputs(inputs)
        .build();
  }

  /**
   * @param lease 本轮租约
   * @param skills 只读内置技能包
   * @param search 绑定本轮外部目录的发现工具
   * @param tools 仅由用户在本机选择的能力
   * @param snapshot 需与真实工具一致的本轮快照
   * @param state 当前租约的易失检查点，进程重启后仅恢复对话记录
   */
  @Builder
  private record Bindings(
      List<AgentTool> tools,
      CapabilitySnapshot snapshot,
      AgentStateStore state,
      RunLease lease,
      DesktopSkills skills,
      ToolSearch search)
      implements RunBindings {
    @Override
    public void register(
        RunToolRegistry registry,
        SelectedTaskModel model,
        AtomicReference<ToolOutcome.AwaitingDecision<?>> pending,
        AtomicReference<ToolOutcome.OutcomeUnknown<?>> unknown) {
      tools.forEach(registry::add);
      registry.addDiscovery(lease, search, skills, null, Schedulers.boundedElastic());
    }

    @Override
    public HarnessAgent openHarness(
        SelectedTaskModel model,
        Toolkit toolkit,
        TaskExecutionMiddleware execution,
        ContextCompactionMiddleware compaction,
        LangfuseAgentMiddleware tracing) {
      return HarnessFactory.desktop(model, state, toolkit, execution, compaction, snapshot);
    }

    @Override
    public List<Msg> resume(
        RunLease lease, AgentStateStore store, List<Msg> fallback, Consumer<List<Msg>> restore) {
      return CheckpointInput.restore(
          lease,
          store,
          fallback,
          restore,
          calls -> {
            throw new DesktopFailure(DesktopFailure.UNCERTAIN);
          });
    }

    @Override
    public void external(
        RequireExternalExecutionEvent event,
        RunLease lease,
        AtomicReference<EngineRunResult> paused,
        AtomicBoolean resolved) {
      throw new DesktopFailure(DesktopFailure.EXPIRED);
    }
  }
}
