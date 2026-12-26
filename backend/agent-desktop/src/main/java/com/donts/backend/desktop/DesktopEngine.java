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
import com.donts.backend.agent.infrastructure.engine.AgentRuntime;
import com.donts.backend.agent.infrastructure.engine.EnginePersistencePorts;
import com.donts.backend.agent.infrastructure.engine.LeaseExecutionContext;
import com.donts.backend.agent.infrastructure.engine.RunBindings;
import com.donts.backend.agent.infrastructure.engine.RunToolRegistry;
import com.donts.backend.agent.infrastructure.engine.ToolSearch;
import com.donts.backend.agent.infrastructure.engine.checkpoint.DurableCheckpoint;
import com.donts.backend.agent.infrastructure.engine.context.AgentConversationCompactionSummarizer;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelFactory;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.agent.infrastructure.execution.task.AgentModelGate;
import com.donts.backend.desktop.mcp.DesktopMcp;
import com.donts.backend.desktop.workspace.WorkspaceApproval;
import com.donts.backend.desktop.workspace.WorkspaceTools;
import io.agentscope.core.event.RequireExternalExecutionEvent;
import io.agentscope.core.message.ContentBlock;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.durable.HarnessContext;
import java.nio.file.Path;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.Function;
import java.util.stream.Collectors;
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
   * @param runtime 当前租约的共享执行入口
   * @param snapshot 原始授权上界
   * @param tools 主会话工具
   * @param credentials 仅在本次宿主授权期间存活的凭据
   * @param external 仅当前主回合的外部连接
   */
  record Binding(
      LocalRun run,
      LocalModels models,
      AgentRuntime runtime,
      CapabilitySnapshot snapshot,
      List<AgentTool> tools,
      DesktopMcp.Session external,
      Credentials credentials) {
    SelectedTaskModel selected() {
      return runtime.selected();
    }
  }

  Binding bind(
      LocalRun run, Conversation conversation, Credentials credentials, DesktopMemory memory) {
    DesktopMcp mcp = credentials.mcp();
    Conversation.Turn turn = run.turn();
    RunLease lease = run.lease();
    Path root = conversation.root() == null ? null : Path.of(conversation.workspace());
    List<AgentTool> tools =
        new ArrayList<>(workspaceTools(run, root, turn.input(), conversation.root()));
    DesktopMemory.Session personal = turn.active() ? memory.bind(run, conversation) : null;
    if (personal != null) {
      tools.addAll(personal.tools());
    }
    DesktopMcp.Session external = mcp == null ? null : mcp.bind(run.approvals(), run::keepRunning);
    if (external != null) {
      tools.add(external.tool());
    }
    CapabilitySnapshot snapshot = capabilities(lease, tools);
    LocalModels models = new LocalModels(run, snapshot, turn.input(), credentials.key());
    EnginePersistencePorts ports =
        EnginePersistencePorts.builder()
            .fence(run)
            .budgets(models)
            .history(run)
            .streams(run)
            .personalMemory(personal)
            .build();
    AgentRuntime runtime =
        AgentRuntime.builder()
            .lease(lease)
            .control(run)
            .models(models)
            .factory(factories.apply(models))
            .gate(gate)
            .ports(ports)
            .build();
    return new Binding(run, models, runtime, snapshot, List.copyOf(tools), external, credentials);
  }

  EngineRunResult execute(
      Binding task,
      Conversation conversation,
      HarnessContext harness,
      AgentTool delegation,
      BackgroundCompletion completion) {
    LocalRun run = task.run();
    RunInput input = input(run, task.snapshot()).toBuilder().background(completion).build();
    DurableCheckpoint state = new DurableCheckpoint(harness, run.lease());
    List<AgentTool> tools = new ArrayList<>(task.tools());
    tools.add(delegation);
    ToolSearch search = ToolSearch.desktop(task.external(), Schedulers.boundedElastic());
    Bindings bindings = new Bindings(run, tools, skills, search);
    return task.runtime().execute(input, run, state, bindings);
  }

  private static List<AgentTool> workspaceTools(
      LocalRun run, Path root, Conversation.Input request, Conversation.Grant grant) {
    if (root == null) {
      return List.of();
    }
    WorkspaceApproval approval =
        !run.turn().active() || "read".equals(request.access()) ? null : run.approvals();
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
   * @param run 当前授权及审批账本
   * @param tools 主轮获准使用的工具，含只读分工
   * @param skills 只读内置技能包
   * @param search 绑定本轮外部目录的发现工具
   */
  private record Bindings(
      LocalRun run, List<AgentTool> tools, DesktopSkills skills, ToolSearch search)
      implements RunBindings, RunBindings.Approvals {
    @Override
    public Optional<Approvals> approvals() {
      return Optional.of(this);
    }

    @Override
    public Host host() {
      return Host.LOCAL;
    }

    @Override
    public void register(
        LeaseExecutionContext context,
        RunToolRegistry registry,
        AtomicReference<ToolOutcome.AwaitingDecision<?>> pending,
        AtomicReference<ToolOutcome.OutcomeUnknown<?>> unknown) {
      tools.forEach(registry::add);
      registry.addDiscovery(run.lease(), search, skills, null, Schedulers.boundedElastic());
    }

    @Override
    public List<ContentBlock> receipts(
        RunLease lease, List<ToolUseBlock> calls, List<AgentTool> registered) {
      return run.approvals().receipts(calls, registered);
    }

    @Override
    public void external(
        RequireExternalExecutionEvent event,
        RunLease lease,
        AtomicReference<EngineRunResult> paused,
        AtomicBoolean resolved) {
      paused.compareAndSet(null, run.approvals().paused());
    }
  }
}
