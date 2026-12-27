package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.capability.TaskToolCatalog;
import com.donts.backend.agent.application.execution.LoopProgressGuard;
import com.donts.backend.agent.application.execution.dto.IncompleteModelOutputException;
import com.donts.backend.agent.application.execution.dto.IncompleteModelOutputException.Reason;
import com.donts.backend.agent.application.execution.port.ExecutionRecorder;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining;
import com.donts.backend.agent.application.task.dto.ExecutionPolicySnapshot;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.trace.ExecutionMessages;
import com.donts.backend.agent.infrastructure.engine.trace.ToolExecutionTrace;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.agent.Agent;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.event.AgentEvent;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.middleware.ActingInput;
import io.agentscope.core.middleware.MiddlewareBase;
import io.agentscope.core.middleware.ModelCallInput;
import io.agentscope.core.middleware.ReasoningInput;
import io.agentscope.core.model.ToolSchema;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CancellationException;
import java.util.function.BooleanSupplier;
import java.util.function.Function;
import reactor.core.publisher.Flux;
import reactor.core.publisher.SynchronousSink;
import reactor.core.scheduler.Scheduler;

/**
 * 为 AgentScope 调用核验执行权、整理模型工具目录，按冻结授权预留原生工具预算并记录轨迹。
 * 模型请求由 {@link SelectedTaskModel} 独立绑定和计量；应用调度器已接管的工具不重复记账。
 */
public class TaskExecutionMiddleware implements MiddlewareBase {
  /** 任务预算查询、预留与结算端口。 */
  private final TaskBudgetStore budgets;

  /** 结构化执行轨迹持久化端口。 */
  private final ExecutionRecorder history;

  /** 当前运行可信租约。 */
  private final RunLease lease;

  /** 当前预算周期冻结的执行策略与限额。 */
  private final ExecutionPolicySnapshot policy;

  /** 准入时冻结的能力快照。 */
  private final CapabilitySnapshot snapshot;

  /** 检查执行是否仍获授权并持有有效租约的回调。 */
  private final BooleanSupplier active;

  /** 运行阻塞调用和事件回调的有界调度器。 */
  private final Scheduler blocking;

  /** 已由应用层 ToolDispatcher 统一管理预算与轨迹的工具名集合，避免重复扣费与重复记账。 */
  private final Set<String> dispatchedToolNames;

  /** 可选防空转守卫，用于保护未经 ToolDispatcher 派发的原生工具。 */
  private final LoopProgressGuard loopGuard;

  /** 需要触发回合级增量 Checkpoint 与 outputs/ 同步的沙箱写/执行工具集合。 */
  private static final Set<String> SANDBOX_MUTATION_TOOLS =
      Set.of(AgentToolNames.WRITE_FILE, AgentToolNames.EDIT_FILE, AgentToolNames.EXECUTE);

  /** 沙箱写/执行工具批次完成后的单次增量 Checkpoint 与 outputs/ 同步回调（可选）。 */
  private volatile Runnable sandboxBatchComplete;

  /**
   * 构造绑定当前运行输入、能力快照与统一防空转守卫的执行中间件。
   *
   * @param budgets 预算存储端口
   * @param history 执行轨迹存储端口
   * @param lease 当前运行可信租约
   * @param policy 当前冻结执行策略
   * @param snapshot 当前冻结能力快照
   * @param active 活跃状态检查回调
   * @param blocking 阻塞调用调度器
   * @param dispatchedToolNames 由 ToolDispatcher 接管的工具名称集合
   * @param loopGuard 统一防空转守卫，可为空
   */
  public TaskExecutionMiddleware(
      TaskBudgetStore budgets,
      ExecutionRecorder history,
      RunLease lease,
      ExecutionPolicySnapshot policy,
      CapabilitySnapshot snapshot,
      BooleanSupplier active,
      Scheduler blocking,
      Set<String> dispatchedToolNames,
      LoopProgressGuard loopGuard) {
    if (policy == null || policy.initialOptions() == null || snapshot == null) {
      throw new IllegalStateException("Missing current execution policy or capabilities");
    }
    this.budgets = budgets;
    this.history = history;
    this.lease = lease;
    this.policy = policy;
    this.snapshot = snapshot;
    this.active = active;
    this.blocking = blocking;
    this.dispatchedToolNames = Set.copyOf(dispatchedToolNames);
    this.loopGuard = loopGuard;
  }

  /**
   * 注册沙箱写/执行工具批次完成回调，用于在整批工具 {@code doOnComplete} 后统一执行 1 次增量 Checkpoint 与产物同步。
   *
   * @param handler 批次收口回调
   */
  public void onSandboxBatchComplete(Runnable handler) {
    sandboxBatchComplete = handler;
  }

  ExecutionBudgetRemaining budget() {
    return budgets.remaining(lease);
  }

  ModelExecutionOptions modelOptions() {
    return policy.initialOptions();
  }

  @Override
  public int order() {
    return 10000;
  }

  @Override
  public Flux<AgentEvent> onModelCall(
      Agent agent,
      RuntimeContext ctx,
      ModelCallInput input,
      Function<ModelCallInput, Flux<AgentEvent>> next) {
    return Flux.defer(
            () -> {
              if (!active.getAsBoolean()) {
                return Flux.error(new CancellationException());
              }
              if (!(input.model() instanceof SelectedTaskModel)) {
                return Flux.error(new IllegalStateException("Unbound task model"));
              }
              List<ToolSchema> tools = ModelToolCatalog.schemas(input.tools());
              ModelCallInput request =
                  new ModelCallInput(input.messages(), tools, input.options(), input.model());
              return next.apply(request).publishOn(blocking, 1);
            })
        .subscribeOn(blocking);
  }

  @Override
  public Flux<AgentEvent> onReasoning(
      Agent agent,
      RuntimeContext ctx,
      ReasoningInput input,
      Function<ReasoningInput, Flux<AgentEvent>> next) {
    return Flux.defer(
            () -> {
              ExecutionMessages messages = new ExecutionMessages(history, lease);
              ExecutionMessages.Pending pending =
                  ctx == null ? null : ctx.get(ExecutionMessages.Pending.class);
              return next.apply(input)
                  .publishOn(blocking, 1)
                  .doOnNext(messages::accept)
                  .doOnComplete(() -> messages.complete(pending));
            })
        .subscribeOn(blocking);
  }

  @Override
  public Flux<AgentEvent> onActing(
      Agent agent,
      RuntimeContext ctx,
      ActingInput input,
      Function<ActingInput, Flux<AgentEvent>> next) {
    return Flux.defer(
            () -> {
              // 信任恢复断点中的原审批调用；调度器负责首次派发及其执行轨迹。
              List<ToolUseBlock> tracedCalls = new ArrayList<>();
              for (ToolUseBlock call : input.toolCalls()) {
                if (!active.getAsBoolean()) {
                  return Flux.error(new CancellationException());
                }
                if (!TaskToolCatalog.allows(call.getName())
                    || !snapshot.toolNames().contains(call.getName())) {
                  return Flux.error(new IllegalStateException("Tool ACL denied"));
                }
                boolean dispatched = dispatchedToolNames.contains(call.getName());
                if (dispatched) {
                  continue;
                }
                boolean ask = snapshot.askToolNames().contains(call.getName());
                String hash =
                    DigestUtils.sha256Hex(
                        JsonUtils.toCanonicalJson(
                            call.getInput() == null ? java.util.Map.of() : call.getInput()));
                budgets.reserveTool(lease, call.getName(), call.getId(), hash, ask, false);
                tracedCalls.add(call);
              }
              // 2. 判定本批次是否包含沙箱写/执行工具，并为原生工具绑定执行轨迹观察者与批次收口 Checkpoint。
              boolean hasSandboxMutation = containsSandboxMutation(input.toolCalls());
              if (tracedCalls.isEmpty()) {
                return next.apply(input)
                    .publishOn(blocking, 1)
                    .doOnComplete(() -> finishSandboxBatch(hasSandboxMutation));
              }
              ToolExecutionTrace trace =
                  new ToolExecutionTrace(history, lease, tracedCalls, loopGuard);
              return next.apply(input)
                  .publishOn(blocking, 1)
                  .doOnNext(trace::accept)
                  .handle(
                      (AgentEvent event, SynchronousSink<AgentEvent> sink) -> {
                        sink.next(event);
                        if (trace.isNoProgressStopped()) {
                          sink.error(
                              new IncompleteModelOutputException(
                                  Reason.RECOVERY_NO_PROGRESS, true));
                        }
                      })
                  .doOnComplete(() -> finishSandboxBatch(hasSandboxMutation))
                  .doOnError(trace::failed)
                  .doOnCancel(trace::cancelled);
            })
        .subscribeOn(blocking);
  }

  private static boolean containsSandboxMutation(List<ToolUseBlock> toolCalls) {
    if ((toolCalls == null || toolCalls.isEmpty())) {
      return false;
    }
    for (ToolUseBlock call : toolCalls) {
      if (SANDBOX_MUTATION_TOOLS.contains(call.getName())) {
        return true;
      }
    }
    return false;
  }

  private void finishSandboxBatch(boolean hasSandboxMutation) {
    if (!hasSandboxMutation) {
      return;
    }
    Runnable handler = sandboxBatchComplete;
    if (handler != null) {
      handler.run();
    }
  }
}
