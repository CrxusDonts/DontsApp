package com.donts.backend.desktop;

import com.donts.backend.agent.application.capability.TaskToolCatalog;
import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.execution.dto.ToolOutcome;
import com.donts.backend.agent.application.model.port.ModelAccess;
import com.donts.backend.agent.application.sandbox.dto.ExecutionInputs;
import com.donts.backend.agent.application.task.dto.BackgroundCompletion;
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
import com.donts.backend.agent.infrastructure.engine.checkpoint.DurableCheckpoint;
import com.donts.backend.agent.infrastructure.engine.checkpoint.FencedAgentStateStore;
import com.donts.backend.agent.infrastructure.engine.context.AgentConversationCompactionSummarizer;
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
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.Toolkit;
import io.agentscope.durable.HarnessContext;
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

  /** 会话手动压缩与主任务共用供应商工厂和模型并发门禁，独立于项目工具与审批。 */
  AgentConversationCompactionSummarizer summarizer(ModelAccess access) {
    return new AgentConversationCompactionSummarizer(
        factories.apply(access), gate, Schedulers.boundedElastic(), AgentTracer.noop());
  }

  /** 不进入框架输入或账户文件，主轮续跑时仅能沿用本任务授权。
   * @param key 本机模型凭据
   * @param mcp 此次会话输入的外部授权
   */
  record Credentials(String key, DesktopMcp mcp) {
    @Override
    public String toString() {
      return "Credentials[redacted]";
    }
  }

  /** 当前进程重新授权的模型和工具，生命周期不超过本轮及其未结束的后台分工。
   * @param run 本次授权的任务
   * @param models 父子共用的预算和模型入口
   * @param selected 主模型
   * @param snapshot 原始授权上界
   * @param tools 主会话工具
   * @param memory 当前主回合记忆
   * @param credentials 仅在本次宿主授权期间存活的凭据
   * @param external 仅当前主回合的外部连接
   */
  record Binding(
      LocalRun run,
      LocalModels models,
      SelectedTaskModel selected,
      CapabilitySnapshot snapshot,
      List<AgentTool> tools,
      DesktopMemory.Session memory,
      DesktopMcp.Session external,
      Credentials credentials) {}

  Binding bind(
      LocalRun run, Conversation conversation, String key, DesktopMemory memory, DesktopMcp mcp) {
    Conversation.Turn turn = run.turn();
    RunLease lease = run.lease();
    Path root = conversation.root() == null ? null : Path.of(conversation.workspace());
    List<AgentTool> tools =
        new ArrayList<>(workspaceTools(run, root, turn.input(), conversation.root()));
    DesktopMemory.Session personal = turn.active() ? memory.bind(run, conversation) : null;
    if (personal != null) {
      tools.addAll(personal.tools());
    }
    DesktopMcp.Session external = mcp == null ? null : mcp.bind(run, run::keepRunning);
    if (external != null) {
      tools.add(external.tool());
    }
    CapabilitySnapshot snapshot = capabilities(lease, tools);
    LocalModels models = new LocalModels(run, snapshot, turn.input(), key);
    SelectedTaskModel selected = new SelectedTaskModel(models, factories.apply(models), lease);
    selected.setKeepRunning(run::keepRunning);
    selected.setModelGate(gate);
    selected.setTracer(AgentTracer.noop());
    return new Binding(
        run,
        models,
        selected,
        snapshot,
        List.copyOf(tools),
        personal,
        external,
        new Credentials(key, mcp));
  }

  String execute(
      Binding task,
      Conversation conversation,
      HarnessContext harness,
      AgentTool delegation,
      BackgroundCompletion completion) {
    LocalRun run = task.run();
    RunLease lease = run.lease();
    LocalModels models = task.models();
    CapabilitySnapshot snapshot = task.snapshot();
    SelectedTaskModel selected = task.selected();
    List<AgentTool> tools = new ArrayList<>(task.tools());
    tools.add(delegation);
    RunInput input = input(run, snapshot).toBuilder().background(completion).build();
    FencedAgentStateStore state =
        new FencedAgentStateStore(new DurableCheckpoint(harness, lease), run, lease);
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
            .personalMemory(task.memory())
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
            .search(ToolSearch.desktop(task.external(), Schedulers.boundedElastic()))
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
    WorkspaceApproval approval =
        !run.turn().active() || "read".equals(request.access()) ? null : run;
    WorkspaceTools workspace =
        new WorkspaceTools(root, run::keepRunning, approval, run.getCommandMode());
    if (!workspace.matchesRoot(grant.identity())) {
      throw new DesktopFailure(DesktopFailure.UNAVAILABLE);
    }
    return workspace.tools();
  }

  private static RunInput input(LocalRun run, CapabilitySnapshot snapshot) {
    RunLease lease = run.lease();
    Conversation.Input request = run.turn().input();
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
        .history(run.history())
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
   * @param state 同一任务有执行权时可读写的框架检查点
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
