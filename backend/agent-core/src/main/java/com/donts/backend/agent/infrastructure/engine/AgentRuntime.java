package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.capability.TaskToolCatalog;
import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.execution.port.RunControl;
import com.donts.backend.agent.application.model.port.TaskModelRequestPort;
import com.donts.backend.agent.application.task.dto.BackgroundCompletion;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.StreamSink;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.RunBindings.Host;
import com.donts.backend.agent.infrastructure.engine.RunBindings.Sandbox;
import com.donts.backend.agent.infrastructure.engine.checkpoint.FencedAgentStateStore;
import com.donts.backend.agent.infrastructure.engine.context.BackgroundInput;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelGate;
import com.donts.backend.agent.infrastructure.engine.model.RuntimeModelFactory;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.agent.infrastructure.engine.observability.TraceRequest;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.message.Msg;
import io.agentscope.core.state.AgentStateStore;
import io.agentscope.harness.agent.sandbox.SandboxContext;
import io.opentelemetry.api.trace.Span;
import io.opentelemetry.context.Scope;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.concurrent.CancellationException;
import java.util.function.Consumer;
import lombok.Builder;

/**
 * 可嵌入的 Java 执行入口。每次受理按可信租约装配一份，宿主提供资源和持久化端口。
 * 不启动容器、线程池或调度循环，主回合与派生调用共用同一模型门禁和预算绑定。
 */
public final class AgentRuntime {
  /** 只在此运行身份下读写状态。 */
  private final RunLease lease;

  /** 宿主的执行截止时间和取消信号。 */
  private final RunControl control;

  /** 当前账号授权的模型请求和预算入口。 */
  private final TaskModelRequestPort models;

  /** 本轮唯一的主模型，派生模型由它按需构造。 */
  private final SelectedTaskModel selected;

  /** 宿主提供的存储、流、预算和记忆端口。 */
  private final EnginePersistencePorts ports;

  /** 由宿主选择是否启用观测。 */
  private final AgentTracer tracer;

  @Builder
  private AgentRuntime(
      RunLease lease,
      RunControl control,
      TaskModelRequestPort models,
      RuntimeModelFactory factory,
      AgentModelGate gate,
      EnginePersistencePorts ports) {
    this.lease = Objects.requireNonNull(lease);
    this.control = Objects.requireNonNull(control);
    this.models = Objects.requireNonNull(models);
    this.ports = Objects.requireNonNull(ports);
    this.tracer = ports.tracer();
    selected = new SelectedTaskModel(models, Objects.requireNonNull(factory), lease);
    selected.setKeepRunning(control::keepRunning);
    selected.setModelGate(Objects.requireNonNull(gate, "gate"));
    selected.setTracer(tracer);
  }

  /** 按原权限、门禁与预算派生后台模型。宿主可为子任务登记请求，不能替换主回合的运行控制。 */
  public SelectedTaskModel delegatedModel(Consumer<String> onRequest) {
    return selected.forDelegation(Objects.requireNonNull(onRequest));
  }

  /** 宿主申请外部资源前也必须核验同一份冻结授权。 */
  public static void validate(RunInput input, Host host) {
    RunLease lease = input.lease();
    CapabilitySnapshot snapshot = input.capabilities();
    if (lease.childId() != null
        || snapshot == null
        || !snapshot.taskId().equals(lease.taskId())
        || snapshot.admissionGoalRevision() > lease.goalRevision()
        || input.policy() == null) {
      throw new IllegalStateException("Invalid task execution snapshot");
    }
    switch (host) {
      case CLOUD -> TaskToolCatalog.expected(snapshot);
      case LOCAL -> TaskToolCatalog.local(snapshot);
    }
  }

  /**
   * 执行一个主回合。持久化断点、审批挂起、交付核验和后台续答走同一个 AgentScope 循环。
   *
   * @param input 当前目标的冻结输入与授权
   * @param stream 增量输出
   * @param checkpoint 宿主持有的原始检查点存储，核心统一施加租约围栏
   * @param bindings 本轮可用工具和宿主审批接入点
   * @return 完成、待确认、外部结果未知或失败
   */
  public EngineRunResult execute(
      RunInput input, StreamSink stream, AgentStateStore checkpoint, RunBindings bindings) {
    Objects.requireNonNull(stream, "stream");
    Objects.requireNonNull(checkpoint, "checkpoint");
    if (!lease.equals(input.lease())) {
      throw new IllegalArgumentException("Run lease mismatch");
    }
    validate(input, bindings.host());
    CapabilitySnapshot snapshot = input.capabilities();
    Optional<Sandbox> sandbox = bindings.sandbox(input, control);
    if (snapshot.sandboxEnabled() != sandbox.isPresent()) {
      throw new IllegalStateException("Sandbox binding does not match task authorization");
    }
    if ((!snapshot.askToolNames().isEmpty()
            || snapshot.toolNames().contains(AgentToolNames.ASK_USER))
        && bindings.approvals().isEmpty()) {
      throw new IllegalStateException("Missing required approval binding");
    }
    if (!input.deliveryRequirements().isEmpty() && bindings.deliveryCheck().isEmpty()) {
      throw new IllegalStateException("Missing required delivery check");
    }
    if (!control.keepRunning()) {
      throw new CancellationException();
    }
    Span rootSpan = startRunSpan(input);
    try (Scope ignored = rootSpan.makeCurrent()) {
      FencedAgentStateStore guarded =
          new FencedAgentStateStore(
              checkpoint,
              ports.fence(),
              lease,
              () -> sandbox.ifPresent(value -> value.beforeCheckpoint().run()));
      LeaseExecutionContext context =
          LeaseExecutionContext.builder().input(input).stream(stream)
              .control(control)
              .guarded(guarded)
              .sandbox(sandbox)
              .visionSupported(() -> models.supportsVision(lease))
              .build();
      RuntimeContext runtime =
          RuntimeContext.builder().userId(lease.ownerId()).sessionId(lease.runId()).build();
      sandbox.ifPresent(
          value -> {
            SandboxContext remote =
                SandboxContext.builder().externalSandbox(value.environment()).build();
            runtime.put(SandboxContext.class, remote);
          });
      List<Msg> messages;
      if (input.background() == null) {
        messages = HistoryMessages.initial(input, checkpoint, bindings);
      } else {
        // 只由已验证的任务接续设置本轮身份。合成消息中携带的证据本身不能证明来源。
        messages = BackgroundInput.resume(input.background(), guarded.checkpoint());
        runtime.put(BackgroundCompletion.class, input.background());
      }
      AgentScopeLoop loop = new AgentScopeLoop(context, ports, bindings);
      EngineRunResult result = loop.execute(selected, messages, runtime);
      finishRunSpan(rootSpan, result);
      return result;
    } catch (RuntimeException | Error failure) {
      tracer.failSpan(rootSpan, failure);
      throw failure;
    } finally {
      rootSpan.end();
    }
  }

  private Span startRunSpan(RunInput runInput) {
    CapabilitySnapshot snapshot = runInput.capabilities();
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
    } else if (result instanceof EngineRunResult.Failed failed) {
      tracer.finishSpan(
          rootSpan, failed.diagnostic(), AgentTracer.LEVEL_ERROR, failed.blockerCode());
    }
  }
}
