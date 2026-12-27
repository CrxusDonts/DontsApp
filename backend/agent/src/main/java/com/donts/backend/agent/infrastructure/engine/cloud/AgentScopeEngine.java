package com.donts.backend.agent.infrastructure.engine.cloud;

import com.donts.backend.agent.application.execution.dto.DeliveryProgress;
import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.execution.dto.IncompleteModelOutputException;
import com.donts.backend.agent.application.execution.port.RunControl;
import com.donts.backend.agent.application.execution.port.ToolDispatchRegistry;
import com.donts.backend.agent.application.model.port.TaskModelRequestPort;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.AgentEngine;
import com.donts.backend.agent.application.task.port.StreamSink;
import com.donts.backend.agent.domain.task.model.TaskBlockerCode;
import com.donts.backend.agent.infrastructure.engine.AgentRuntime;
import com.donts.backend.agent.infrastructure.engine.EnginePersistencePorts;
import com.donts.backend.agent.infrastructure.engine.LeaseExecutionContext;
import com.donts.backend.agent.infrastructure.engine.RunBindings;
import com.donts.backend.agent.infrastructure.engine.RunToolRegistry;
import com.donts.backend.agent.infrastructure.engine.approval.ApprovalResumption;
import com.donts.backend.agent.infrastructure.engine.durable.cloud.CloudCheckpoint;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelGate;
import com.donts.backend.agent.infrastructure.engine.model.provider.AgentModelFactory;
import com.donts.backend.agent.infrastructure.engine.sandbox.SandboxExecution;
import com.donts.backend.agent.infrastructure.sandbox.DemandSandbox;
import io.agentscope.core.message.ContentBlock;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.tool.AgentTool;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.CancellationException;
import java.util.function.Function;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;
import reactor.core.Disposable;
import reactor.core.publisher.Mono;

/** 云端为共享执行入口提供业务工具、持久化端口、审批和受控沙箱生命周期。 */
@Component
@RequiredArgsConstructor
public class AgentScopeEngine implements AgentEngine {
  /** 云端存储和阻塞调度端口。 */
  private final EnginePersistencePorts ports;

  /** 当前 Durable 回合的原生状态存储。 */
  private final CloudCheckpoint.Factory checkpoints;

  /** 按每次请求的选型构造模型。 */
  private final AgentModelFactory modelFactory;

  /** 按请求提交会话模型选择与预算事务。 */
  private final TaskModelRequestPort modelSelections;

  /** 服务内共享的模型并发门。 */
  private final AgentModelGate modelGate;

  /** 远端沙箱的授权和资源生命周期。 */
  private final SandboxExecution sandboxExecution;

  /** 任务材料与交付要求。 */
  private final AgentInitialInputAssembler materials;

  /** 正式提案与回执。 */
  private final ApprovalResumption approvalResumption;

  /** 已注册的业务工具提供者。 */
  private final CloudTools tools;

  @Override
  public EngineRunResult execute(
      RunInput input,
      StreamSink stream,
      RunControl control,
      Function<String, DeliveryProgress> deliveryCheck) {
    RunLease lease = input.lease();
    CapabilitySnapshot snapshot = input.capabilities();
    // 在申请远端资源前核验本次主任务授权。
    AgentRuntime.validate(input, RunBindings.Host.CLOUD);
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
    AgentRuntime runtime =
        AgentRuntime.builder()
            .lease(lease)
            .control(control)
            .models(modelSelections)
            .factory(modelFactory)
            .gate(modelGate)
            .ports(ports)
            .build();
    return runtime.execute(
        runInput, stream, checkpoints.open(lease), new Bindings(session, deliveryCheck));
  }

  /** 只有沙箱会话和输出核验函数随当前运行变化。 */
  @RequiredArgsConstructor
  private final class Bindings implements RunBindings, RunBindings.Approvals {
    /** 仅已获沙箱权限的运行绑定。 */
    private final DemandSandbox session;

    /** 当前任务的交付核验。 */
    private final Function<String, DeliveryProgress> delivery;

    @Override
    public Optional<Function<String, DeliveryProgress>> deliveryCheck() {
      return Optional.ofNullable(delivery);
    }

    @Override
    public Optional<Approvals> approvals() {
      return Optional.of(this);
    }

    @Override
    public Optional<Sandbox> sandbox(RunInput input, RunControl control) {
      return session == null
          ? Optional.empty()
          : Optional.of(sandboxExecution.bind(input, session, control::keepRunning));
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
    public void register(LeaseExecutionContext context, RunToolRegistry registry) {
      tools.register(context, registry, session, ports.agentBlockingScheduler());
    }

    @Override
    public Optional<ToolDispatchRegistry> dispatcher() {
      return Optional.of(tools.toolBridge().registry());
    }

    @Override
    public List<ContentBlock> receipts(
        RunLease lease, List<ToolUseBlock> calls, List<AgentTool> registered) {
      return ports.fence().fenced(lease, () -> approvalResumption.resolve(lease, calls));
    }

    @Override
    public Optional<EngineRunResult.PausedForDecision> pending(
        RunLease lease, List<ToolUseBlock> calls) {
      return ports.fence().fenced(lease, () -> approvalResumption.pending(lease, calls));
    }
  }
}
