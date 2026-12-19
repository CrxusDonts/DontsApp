package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.capability.TaskToolCatalog;
import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.execution.dto.ToolOutcome;
import com.donts.backend.agent.application.execution.port.RunControl;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.StreamSink;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.AgentScopeEngine.StreamResult;
import com.donts.backend.agent.infrastructure.engine.approval.UserInputTools;
import com.donts.backend.agent.infrastructure.engine.checkpoint.ApprovalRequiredException;
import com.donts.backend.agent.infrastructure.engine.checkpoint.FencedAgentStateStore;
import com.donts.backend.agent.infrastructure.engine.context.ContextCompactionMiddleware;
import com.donts.backend.agent.infrastructure.engine.interactive.InteractiveAnswerTool;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.observability.LangfuseAgentMiddleware;
import com.donts.backend.agent.infrastructure.engine.observability.MeasuredAgentTools;
import com.donts.backend.agent.infrastructure.engine.skill.SkillToolHandler;
import com.donts.backend.agent.infrastructure.sandbox.DemandSandbox;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.event.AgentEvent;
import io.agentscope.core.event.AgentEventType;
import io.agentscope.core.event.AgentResultEvent;
import io.agentscope.core.event.ModelCallStartEvent;
import io.agentscope.core.event.RequireExternalExecutionEvent;
import io.agentscope.core.event.TextBlockDeltaEvent;
import io.agentscope.core.event.ThinkingBlockDeltaEvent;
import io.agentscope.core.event.ToolCallStartEvent;
import io.agentscope.core.message.Msg;
import io.agentscope.core.tool.Toolkit;
import io.agentscope.harness.agent.HarnessAgent;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CancellationException;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.BooleanSupplier;
import java.util.function.Consumer;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;
import reactor.util.context.Context;

/** 同一租约下的 SDK 流执行环境。桥接工具的停机信号单向写入，任一阶段观察到后立即交回调用者。 */
@Slf4j
@RequiredArgsConstructor
public class LeaseStream {
  /** 单次模型调用流式正文本地缓存字符上限，用于 MAX_TOKENS 截断诊断与续写判定。 */
  private static final int MAX_PARTIAL_TEXT_CHARS = 131_072;

  /** 单次运行租约流执行动态上下文。 */
  private final LeaseExecutionContext context;

  /** 持久化端口、有界调度器与追踪门面集合。 */
  private final EnginePersistencePorts ports;

  /** 原生工具、桥接器、断点恢复与沙箱执行能力集合。 */
  private final EngineToolset tools;

  /** 当前任务专属，由冻结的展示权限决定是否注册。 */
  private InteractiveAnswerTool interactive;

  /** 桥接工具在并行工作线程中产生的首个待决策操作。 */
  private final AtomicReference<ToolOutcome.AwaitingDecision<?>> bridgedPending =
      new AtomicReference<>();

  /** 桥接工具在并行工作线程中产生的首个结果未知操作。 */
  private final AtomicReference<ToolOutcome.OutcomeUnknown<?>> bridgedUnknown =
      new AtomicReference<>();

  HarnessAgent harness(SelectedTaskModel model) {
    RunInput input = context.input();
    RunControl control = context.control();
    DemandSandbox session = context.session();
    RunLease lease = input.lease();
    CapabilitySnapshot snapshot = input.capabilities();
    Set<String> dispatchedNames =
        tools.toolDispatcher() == null ? Set.of() : tools.toolDispatcher().registeredNames();
    TaskExecutionMiddleware execution =
        new TaskExecutionMiddleware(
            ports.budgets(),
            ports.history(),
            lease,
            input.policy(),
            snapshot,
            control::keepRunning,
            ports.agentBlockingScheduler(),
            ports.personalMemory(),
            dispatchedNames,
            tools.toolDispatcher() == null ? null : tools.toolDispatcher().loopGuard());
    Toolkit toolkit =
        unifiedToolkit(lease, control, snapshot, session, bridgedPending, bridgedUnknown);
    if (snapshot.toolNames().contains(AgentToolNames.DELEGATE_TASKS)) {
      SelectedTaskModel childModel = model.forDelegation();
      ModelExecutionOptions childOptions =
          input.policy() == null
              ? ModelExecutionOptions.defaults()
              : input.policy().initialOptions();
      BooleanSupplier delegateVision = resolvedVisionSupported();
      toolkit.registerAgentTool(
          MeasuredAgentTools.wrap(
              tools
                  .delegateTasks()
                  .tool(lease, snapshot, control, childModel, childOptions, delegateVision)));
    }
    ModelExecutionOptions fallbackOptions =
        input.policy() == null ? ModelExecutionOptions.defaults() : input.policy().initialOptions();
    ContextCompactionMiddleware compaction =
        new ContextCompactionMiddleware(
            model.forCompaction(),
            ports.history(),
            lease,
            () -> model.resolveWindowSpec(fallbackOptions),
            control::keepRunning,
            ports.agentBlockingScheduler(),
            ports.tracer());
    LangfuseAgentMiddleware tracing =
        ports.tracer() == null ? null : ports.tracer().middleware("DontsApp");
    model.enableOverflowRecovery();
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

  StreamResult runPhase(HarnessAgent harness, List<Msg> messages, RuntimeContext runtimeContext) {
    RunInput input = context.input();
    RunControl control = context.control();
    DemandSandbox session = context.session();
    RunLease lease = input.lease();
    List<Msg> nextInput;
    try {
      nextInput =
          ports
              .fence()
              .fenced(
                  lease,
                  () ->
                      interactive == null
                          ? tools.approvalResumption().input(lease, context.guarded(), messages)
                          : tools
                              .approvalResumption()
                              .input(lease, context.guarded(), messages, interactive::restore));
    } catch (ApprovalRequiredException stillPending) {
      return new StreamResult(
          null,
          new EngineRunResult.PausedForDecision(null, null, "等待用户确认挂起提案。"),
          false,
          false,
          null);
    }
    if (!control.keepRunning()) {
      throw new CancellationException();
    }
    AtomicReference<String> answer = new AtomicReference<>();
    StringBuilder partialText = new StringBuilder();
    AtomicReference<EngineRunResult> stoppedSignal = new AtomicReference<>();
    AtomicBoolean external = new AtomicBoolean();
    AtomicBoolean modelCalled = new AtomicBoolean();
    AtomicBoolean cancelledBySignal = new AtomicBoolean();
    Mono<Void> cancelSignal =
        control.cancelSignal().doOnSuccess(ignored -> cancelledBySignal.set(true));
    Consumer<Throwable> droppedErrorHandler =
        dropped -> {
          if (dropped instanceof CancellationException) {
            log.debug("Agent stream cancelled and dropped signal: taskId={}", lease.taskId());
          } else {
            log.warn(
                "Agent stream dropped error after termination: taskId={}, cause={}",
                lease.taskId(),
                dropped == null ? "unknown" : dropped.getClass().getSimpleName());
          }
        };
    RuntimeException failure = null;
    try {
      io.opentelemetry.context.Context currentOtel = io.opentelemetry.context.Context.current();
      Flux<AgentEvent> eventStream =
          harness
              .streamEvents(nextInput, runtimeContext)
              .subscribeOn(ports.agentBlockingScheduler())
              .publishOn(ports.agentBlockingScheduler(), 1)
              .takeUntilOther(cancelSignal)
              .doOnNext(
                  event -> {
                    if (session != null) {
                      session.throwIfFailed();
                    }
                    consume(
                        event,
                        input,
                        context.stream(),
                        answer,
                        partialText,
                        stoppedSignal,
                        external,
                        modelCalled);
                  })
              .contextWrite(Context.of("reactor.onErrorDropped.local", droppedErrorHandler));
      if (ports.tracer() != null && ports.tracer().isEnabled()) {
        eventStream = ports.tracer().withOtelContext(eventStream, currentOtel);
      }
      eventStream.blockLast(ports.budgets().remaining(lease).phaseDeadline());
    } catch (RuntimeException error) {
      if (cancelledBySignal.get() || !control.keepRunning()) {
        throw error;
      }
      failure = error;
    }
    if (cancelledBySignal.get() || !control.keepRunning()) {
      throw new CancellationException();
    }
    EngineRunResult stopped =
        stoppedForToolOutcome(stoppedSignal.get(), bridgedPending.get(), bridgedUnknown.get());
    return new StreamResult(
        answer.get(), partialText.toString(), stopped, external.get(), modelCalled.get(), failure);
  }

  private Toolkit unifiedToolkit(
      RunLease lease,
      RunControl control,
      CapabilitySnapshot snapshot,
      DemandSandbox session,
      AtomicReference<ToolOutcome.AwaitingDecision<?>> bridgedPending,
      AtomicReference<ToolOutcome.OutcomeUnknown<?>> bridgedUnknown) {
    BooleanSupplier active = control::keepRunning;
    Toolkit toolkit = new Toolkit();
    for (Toolkit source : collectToolSources(lease, active, snapshot, session)) {
      for (String name : source.getToolNames()) {
        toolkit.registerAgentTool(MeasuredAgentTools.wrap(source.getTool(name)));
      }
    }
    if (snapshot.toolNames().contains(AgentToolNames.SHOW_INTERACTIVE)) {
      if (interactive == null) {
        interactive = new InteractiveAnswerTool(FencedAgentStateStore.checkpointId(lease));
      }
      toolkit.registerAgentTool(MeasuredAgentTools.wrap(interactive));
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
      toolkit.registerAgentTool(MeasuredAgentTools.wrap(skillTool));
    }
    if (snapshot.toolNames().contains(UserInputTools.ASK_USER)) {
      if (tools.userInputTools() == null) {
        throw new IllegalStateException("UserInputTools unavailable");
      }
      Toolkit userInput = tools.userInputTools().toolkit(lease);
      toolkit.registerAgentTool(
          MeasuredAgentTools.wrap(userInput.getTool(UserInputTools.ASK_USER)));
    }
    // 将统一应用层 ToolDispatcher 管理的全部工具（如 search / read_ref / memory）桥接注册到工具箱。
    if (tools.toolBridge() != null) {
      tools
          .toolBridge()
          .attach(toolkit, lease, snapshot, control, session, bridgedPending, bridgedUnknown);
    }
    for (String name : Set.copyOf(toolkit.getToolNames())) {
      if (!snapshot.toolNames().contains(name)) {
        toolkit.removeTool(name);
      }
    }
    return toolkit;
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

  /** 在最后一次正文增量中一次交付已验证的演示，保持消息历史和最终答复完全一致。 */
  String finalAnswer(String text, StreamSink stream) {
    if (interactive == null || text == null) {
      return text;
    }
    String answer = interactive.attach(text);
    if (answer.length() > text.length()) {
      stream.accept(answer.substring(text.length()));
    }
    return answer;
  }

  private BooleanSupplier resolvedVisionSupported() {
    return context.visionSupported() == null ? () -> false : context.visionSupported();
  }

  private void consume(
      AgentEvent event,
      RunInput runInput,
      StreamSink stream,
      AtomicReference<String> result,
      StringBuilder partialText,
      AtomicReference<EngineRunResult> paused,
      AtomicBoolean external,
      AtomicBoolean modelCalled) {
    RunLease lease = runInput.lease();
    // 1. 非增量控制事件前先刷新流式输出边界，保证事件时序严格有序。
    if (!(event instanceof TextBlockDeltaEvent) && !(event instanceof ThinkingBlockDeltaEvent)) {
      stream.boundary();
    }
    if (event instanceof ModelCallStartEvent) {
      modelCalled.set(true);
      partialText.setLength(0);
      ports.history().progress(lease, "model");
    } else if (event instanceof ToolCallStartEvent tool
        && TaskToolCatalog.allows(tool.getToolCallName())) {
      ports.history().progress(lease, "preparing:" + tool.getToolCallName());
    } else if (event instanceof ThinkingBlockDeltaEvent thinking) {
      stream.thinking(thinking.getDelta());
    } else if (event instanceof TextBlockDeltaEvent text) {
      String delta = text.getDelta();
      appendPartialText(partialText, delta);
      stream.accept(delta);
    } else if (event instanceof AgentResultEvent answer) {
      Object status = answer.getResult().getMetadata().get("openai.response.status");
      if (status != null && !"completed".equals(status)) {
        throw new IllegalStateException("Provider result is not completed");
      }
      result.set(answer.getResult().getTextContent());
    } else if (event instanceof RequireExternalExecutionEvent pending) {
      tools.approvalHandler().handleExternalExecution(pending, lease, paused, external);
    } else if (event.getType() == AgentEventType.EXCEED_MAX_ITERS
        || event.getType() == AgentEventType.ALL_TOOLS_DENIED
        || event.getType() == AgentEventType.REQUIRE_USER_CONFIRM
        || event.getType() == AgentEventType.REQUIRE_EXTERNAL_EXECUTION) {
      throw new IllegalStateException("Unsupported execution outcome");
    }
  }

  private static void appendPartialText(StringBuilder partialText, String delta) {
    if (delta == null || delta.isEmpty()) {
      return;
    }
    int remaining = MAX_PARTIAL_TEXT_CHARS - partialText.length();
    if (remaining <= 0) {
      return;
    }
    if (delta.length() <= remaining) {
      partialText.append(delta);
    } else {
      partialText.append(delta, 0, remaining);
    }
  }

  private static EngineRunResult stoppedForToolOutcome(
      EngineRunResult paused,
      ToolOutcome.AwaitingDecision<?> pending,
      ToolOutcome.OutcomeUnknown<?> unknown) {
    if (unknown != null) {
      return new EngineRunResult.OutcomeUnknown(
          null, unknown.operationId(), unknown.targetRef(), unknown.diagnostic());
    }
    if (pending != null) {
      return new EngineRunResult.PausedForDecision(
          pending.proposalId(), pending.proposalKind(), pending.summary());
    }
    return paused;
  }
}
