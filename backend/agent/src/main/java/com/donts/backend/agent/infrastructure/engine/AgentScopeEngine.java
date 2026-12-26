package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.approval.port.ApprovalStore;
import com.donts.backend.agent.application.capability.TaskToolCatalog;
import com.donts.backend.agent.application.execution.dto.DeliveryProgress;
import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.execution.dto.IncompleteModelOutputException;
import com.donts.backend.agent.application.execution.port.ExecutionHistoryStore;
import com.donts.backend.agent.application.execution.port.RunControl;
import com.donts.backend.agent.application.execution.port.ToolDispatchRegistry;
import com.donts.backend.agent.application.material.port.TaskMaterialStore;
import com.donts.backend.agent.application.mcp.port.ExternalActionStore;
import com.donts.backend.agent.application.memory.port.PersonalMemoryStore;
import com.donts.backend.agent.application.model.port.TaskModelRequestPort;
import com.donts.backend.agent.application.skill.port.SkillRuntimePort;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.AgentEngine;
import com.donts.backend.agent.application.task.port.StreamSink;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.application.task.port.TaskStreamStore;
import com.donts.backend.agent.domain.task.model.TaskBlockerCode;
import com.donts.backend.agent.infrastructure.engine.approval.UserInputTools;
import com.donts.backend.agent.infrastructure.engine.checkpoint.ApprovalResumption;
import com.donts.backend.agent.infrastructure.engine.checkpoint.FencedAgentStateStore;
import com.donts.backend.agent.infrastructure.engine.contentedit.DiagramRenderTool;
import com.donts.backend.agent.infrastructure.engine.contentedit.DocumentAuthoringTools;
import com.donts.backend.agent.infrastructure.engine.context.OutputInputMessages;
import com.donts.backend.agent.infrastructure.engine.delegation.DelegateTasksTool;
import com.donts.backend.agent.infrastructure.engine.durable.CloudCheckpoint;
import com.donts.backend.agent.infrastructure.engine.mcp.McpCallToolHandler;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelFactory;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.agent.infrastructure.engine.observability.TraceRequest;
import com.donts.backend.agent.infrastructure.engine.sandbox.SandboxExecution;
import com.donts.backend.agent.infrastructure.engine.tavily.TavilyTools;
import com.donts.backend.agent.infrastructure.execution.task.AgentModelGate;
import com.donts.backend.agent.infrastructure.sandbox.DemandSandbox;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.message.Msg;
import io.agentscope.core.state.AgentStateStore;
import io.agentscope.harness.agent.sandbox.SandboxContext;
import io.opentelemetry.api.trace.Span;
import io.opentelemetry.context.Scope;
import java.time.Duration;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.CancellationException;
import java.util.function.Function;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.stereotype.Component;
import reactor.core.Disposable;
import reactor.core.publisher.Mono;
import reactor.core.scheduler.Scheduler;

/**
 * 精简后的 AgentScope 执行引擎适配器；仅聚焦 Harness 装配、事件流与 ASK 暂停循环、
 * ToolDispatcher 桥接与阶段性交付核验回调，彻底剥离旧版 CandidateSettlement 收口耦合。
 */
@Slf4j
@Component
@RequiredArgsConstructor
public class AgentScopeEngine implements AgentEngine {
  /** 用户主动确认的个人记忆存储，每次模型请求实时读取。 */
  private final PersonalMemoryStore personalMemory;

  /** 内置与外部工具的统一发现入口。 */
  private final ToolSearch toolSearch;

  /** MCP 统一调用与授权申请工具（mcp_call）。 */
  private final McpCallToolHandler mcpCallTool;

  /** 无状态文档读写与局部编辑工具（read_doc / write_doc / edit_doc）。 */
  private final DocumentAuthoringTools documentAuthoringTools;

  /** E2B 离线图表与 HTML 渲染自检工具（render_diagram）。 */
  private final DiagramRenderTool diagramRenderTool;

  /** 按配置装配的精简联网工具（web_search / web_fetch）。 */
  private final TavilyTools tavilyTools;

  /** 将产品审批决议与正式回执接回框架断点。 */
  private final ApprovalResumption approvalResumption;

  /** 框架状态的持久化存储，执行时另加租约隔离。 */
  private final CloudCheckpoint.Factory checkpoints;

  /** 任务租约围栏端口。 */
  private final TaskFence fence;

  /** 任务预算查询、预留与结算端口。 */
  private final TaskBudgetStore budgets;

  /** 任务流式增量与重试重置端口。 */
  private final TaskStreamStore streams;

  /** 任务阶段进展与执行轨迹存储端口。 */
  private final ExecutionHistoryStore history;

  /** 任务冻结材料清单读取端口。 */
  private final TaskMaterialStore materialStore;

  /** 隔离阻塞模型与工具调用的有界调度器。 */
  private final Scheduler agentBlockingScheduler;

  /** 通过官方公开 Builder 装配模型。 */
  private final AgentModelFactory modelFactory;

  /** 显式授权任务的远端沙箱生命周期与作品交付。 */
  private final SandboxExecution sandboxExecution;

  /** 按请求提交会话模型选择与预算事务的应用端口。 */
  private final TaskModelRequestPort modelSelections;

  /** 同进程全部模型请求共享的有界准入。 */
  private final AgentModelGate modelGate;

  /** 标准 Agent Skills 运行期读取端口。 */
  private final SkillRuntimePort agentSkills;

  /** 向用户发起结构化确认的原生 HITL 工具。 */
  private final UserInputTools userInputTools;

  /** 应用层统一工具调度目录端口（提供已接管工具名与防空转守卫）。 */
  private final ToolDispatchRegistry toolDispatcher;

  /** 应用层 ToolHandler 到 AgentScope ToolBase 的桥接器。 */
  private final AgentScopeToolBridge toolBridge;

  /** 首轮由用户明确选定的产物资料。 */
  private final OutputInputMessages outputInputs;

  /** 按父运行权限与预算装配原生子 Agent。 */
  private final DelegateTasksTool delegateTasks;

  /** 提案持久化查询端口（用于判定挂起工具调用是否等待用户确认）。 */
  private final ObjectProvider<ApprovalStore> approvalStore;

  /** Bypass 模式下标记可自动入队的 MCP 操作的可选存储端口。 */
  private final ObjectProvider<ExternalActionStore> externalActions;

  /** Langfuse OpenTelemetry 追踪门面。 */
  private final AgentTracer tracer;

  @Override
  public EngineRunResult execute(
      RunInput input,
      StreamSink stream,
      RunControl control,
      Function<String, DeliveryProgress> deliveryCheck) {
    RunLease lease = input.lease();
    CapabilitySnapshot snapshot = input.capabilities();
    // 1. 核对不可变运行输入与冻结能力快照，确保无历史缺口或越权配置。
    if (snapshot == null
        || !snapshot.taskId().equals(lease.taskId())
        || snapshot.admissionGoalRevision() > lease.goalRevision()
        || input.policy() == null) {
      throw new IllegalStateException("Invalid task execution snapshot");
    }
    TaskToolCatalog.expected(snapshot);
    if (!snapshot.sandboxEnabled()) {
      return executeLease(input, stream, control, deliveryCheck, null);
    }
    // 2. 启用沙箱时挂载按需沙箱与响应取消订阅；正常结束、等待决策或模型超时且沙箱健康时尝试热保持。
    if (!control.keepRunning()) {
      throw new CancellationException();
    }
    try (DemandSandbox session =
        sandboxExecution.demand(lease, snapshot, input.activatedSkills())) {
      Disposable cancelSub =
          control.cancelSignal().subscribe(ignored -> {}, error -> session.close(), session::close);
      boolean cleanEnd = false;
      boolean modelTimeout = false;
      try {
        RunControl sandboxControl =
            new RunControl() {
              @Override
              public boolean keepRunning() {
                if (!control.keepRunning()) {
                  return false;
                }
                sandboxExecution.authorize(lease, session);
                return true;
              }

              @Override
              public Instant deadline() {
                return control.deadline();
              }

              @Override
              public Mono<Void> cancelSignal() {
                return control.cancelSignal();
              }
            };
        EngineRunResult result =
            executeLease(input, stream, sandboxControl, deliveryCheck, session);
        cleanEnd =
            result instanceof EngineRunResult.Completed
                || result instanceof EngineRunResult.PausedForDecision;
        modelTimeout =
            result instanceof EngineRunResult.Failed failed
                && TaskBlockerCode.MODEL_REQUEST_TIMEOUT.getCode().equals(failed.blockerCode());
        return result;
      } catch (RuntimeException error) {
        modelTimeout = isModelTimeout(error);
        throw error;
      } finally {
        cancelSub.dispose();
        boolean finishOk = true;
        try {
          sandboxExecution.finish(lease, session);
        } catch (Exception stopped) {
          finishOk = false;
          /* 失租、撤销或停止时不提交新检查点，远端仍由外层强制关闭。 */
        }
        if (finishOk && !session.hasFatalFailure() && control.keepRunning()) {
          if (cleanEnd) {
            tryParkIdle(session, lease, Duration.ofMinutes(5));
          } else if (modelTimeout) {
            tryParkIdle(session, lease, Duration.ofMinutes(3));
          }
        }
      }
    }
  }

  private static boolean isModelTimeout(Throwable error) {
    IncompleteModelOutputException incomplete = IncompleteModelOutputException.findIn(error);
    return incomplete != null
        && incomplete.getReason() == IncompleteModelOutputException.Reason.REQUEST_TIMEOUT;
  }

  private static void tryParkIdle(DemandSandbox session, RunLease lease, Duration idleTtl) {
    try {
      session.parkIdle(lease, idleTtl);
    } catch (RuntimeException ignored) {
      /* 热保持失败时由 try-with-resources 正常关闭远端实例。 */
    }
  }

  private EngineRunResult executeLease(
      RunInput runInput,
      StreamSink stream,
      RunControl control,
      Function<String, DeliveryProgress> deliveryCheck,
      DemandSandbox session) {
    RunLease lease = runInput.lease();
    CapabilitySnapshot snapshot = runInput.capabilities();
    Span rootSpan = startRunSpan(runInput, lease, snapshot);
    try (Scope ignored = rootSpan.makeCurrent()) {
      EngineRunResult result =
          executeTracedLease(runInput, stream, control, deliveryCheck, session);
      finishRunSpan(rootSpan, result);
      return result;
    } catch (RuntimeException | Error failure) {
      tracer.failSpan(rootSpan, failure);
      throw failure;
    } finally {
      rootSpan.end();
    }
  }

  private Span startRunSpan(RunInput runInput, RunLease lease, CapabilitySnapshot snapshot) {
    Map<String, Object> metadata = new LinkedHashMap<>();
    metadata.put("task_id", lease.taskId());
    metadata.put("run_id", lease.runId());
    metadata.put("goal_revision", lease.goalRevision());
    metadata.put("sandbox_enabled", snapshot.sandboxEnabled());
    if (snapshot.approvalMode() != null) {
      metadata.put("approval_mode", snapshot.approvalMode().getCode());
    }
    TraceRequest traceRequest =
        TraceRequest.builder()
            .spanName("dontsapp.agent.run")
            .traceName("agent.task")
            .observationType("agent")
            .sessionId(lease.conversationId())
            .userId(lease.ownerId())
            .input(runInput.goal())
            .metadata(metadata)
            .build();
    return tracer.startSpan(traceRequest);
  }

  private void finishRunSpan(Span rootSpan, EngineRunResult result) {
    if (result instanceof EngineRunResult.Completed completed) {
      tracer.finishSpan(
          rootSpan, completed.candidateAnswer(), AgentTracer.LEVEL_DEFAULT, "completed");
    } else if (result instanceof EngineRunResult.PausedForDecision paused) {
      tracer.finishSpan(
          rootSpan, paused.summary(), AgentTracer.LEVEL_DEFAULT, "paused_for_decision");
    } else if (result instanceof EngineRunResult.OutcomeUnknown unknown) {
      tracer.finishSpan(
          rootSpan, unknown.diagnostic(), AgentTracer.LEVEL_WARNING, "outcome_unknown");
    } else if (result instanceof EngineRunResult.Failed failed) {
      tracer.finishSpan(
          rootSpan, failed.diagnostic(), AgentTracer.LEVEL_ERROR, failed.blockerCode());
    }
  }

  private EngineRunResult executeTracedLease(
      RunInput runInput,
      StreamSink stream,
      RunControl control,
      Function<String, DeliveryProgress> deliveryCheck,
      DemandSandbox session) {
    RunLease lease = runInput.lease();
    SelectedTaskModel selected =
        new SelectedTaskModel(Objects.requireNonNull(modelSelections), modelFactory, lease);
    selected.setModelGate(modelGate);
    selected.setTracer(tracer);
    selected.setKeepRunning(control::keepRunning);

    AgentStateStore checkpoint = checkpoints.open(lease);
    List<Msg> messages =
        new AgentInitialInputAssembler(checkpoint, outputInputs, materialStore, history)
            .assemble(runInput, session);
    FencedAgentStateStore guarded = executionState(lease, session, checkpoint);
    ExternalActionStore externalActionStore =
        externalActions == null ? null : externalActions.getIfAvailable();
    LeaseExecutionContext leaseContext =
        LeaseExecutionContext.builder().input(runInput).stream(stream)
            .control(control)
            .guarded(guarded)
            .visionSupported(() -> supportsVision(lease))
            .build();
    EnginePersistencePorts ports =
        EnginePersistencePorts.builder()
            .personalMemory(personalMemory)
            .fence(fence)
            .budgets(budgets)
            .history(history)
            .streams(streams)
            .agentBlockingScheduler(agentBlockingScheduler)
            .tracer(tracer)
            .build();
    EngineToolset toolset =
        EngineToolset.builder()
            .toolSearch(toolSearch)
            .mcpCallTool(mcpCallTool)
            .documentAuthoringTools(documentAuthoringTools)
            .diagramRenderTool(diagramRenderTool)
            .tavilyTools(tavilyTools)
            .approvalResumption(approvalResumption)
            .sandboxExecution(sandboxExecution)
            .agentSkills(agentSkills)
            .userInputTools(userInputTools)
            .toolDispatcher(toolDispatcher)
            .toolBridge(toolBridge)
            .delegateTasks(delegateTasks)
            .approvalHandler(approvalHandler())
            .build();
    CloudRunTools bindings =
        new CloudRunTools(leaseContext, ports, toolset, session, externalActionStore);
    RuntimeContext context =
        RuntimeContext.builder().userId(lease.ownerId()).sessionId(lease.runId()).build();
    if (session != null) {
      SandboxContext sandboxContext = SandboxContext.builder().externalSandbox(session).build();
      context.put(SandboxContext.class, sandboxContext);
    }
    return new AgentScopeLoop(leaseContext, ports, bindings)
        .execute(selected, messages, context, deliveryCheck);
  }

  private AgentApprovalEventHandler approvalHandler() {
    ApprovalStore store = approvalStore == null ? null : approvalStore.getIfAvailable();
    return new AgentApprovalEventHandler(store);
  }

  private FencedAgentStateStore executionState(
      RunLease lease, DemandSandbox session, AgentStateStore checkpoint) {
    Runnable executionGuard =
        session == null ? () -> {} : () -> sandboxExecution.authorize(lease, session);
    return new FencedAgentStateStore(checkpoint, fence, lease, executionGuard);
  }

  private boolean supportsVision(RunLease lease) {
    return modelSelections == null || modelSelections.supportsVision(lease);
  }
}
