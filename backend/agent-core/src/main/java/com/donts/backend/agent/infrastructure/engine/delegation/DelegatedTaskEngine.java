package com.donts.backend.agent.infrastructure.engine.delegation;

import com.donts.backend.agent.application.task.dto.DelegatedAssignment;
import com.donts.backend.agent.application.task.dto.DelegatedTaskBatch;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.agent.application.task.port.DelegatedTaskRuntime;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.delegation.ActiveDelegatedRunRegistry.ActiveRunHandle;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.ToolBase;
import io.agentscope.core.tool.ToolCallParam;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CancellationException;
import java.util.function.BiFunction;
import lombok.RequiredArgsConstructor;
import org.apache.commons.lang3.StringUtils;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;
import reactor.core.scheduler.Scheduler;

/** 两端共享的只读委派入口，负责准入、幂等、受限并行流与有序汇总。 */
@RequiredArgsConstructor
public final class DelegatedTaskEngine {
  /** 当前运行所属宿主的子任务记录。 */
  private final DelegatedTaskRuntime tasks;

  /**
   * 父任务的工具调用总预算端口。
   */
  private final TaskBudgetStore budgets;

  /**
   * 确保子任务仍归属当前活跃父运行租约。
   */
  private final TaskFence fence;

  /**
   * 进程内活跃子任务单停信号注册表。
   */
  private final ActiveDelegatedRunRegistry activeRuns;

  /**
   * 隔离 PostgreSQL 与工具阻塞 I/O 的有界调度器。
   */
  private final Scheduler agentBlockingScheduler;

  /**
   * Langfuse OTel 追踪门面。
   */
  private final AgentTracer tracer;

  /** 由可信宿主构造的只读候选工具，注册前仍与父快照和子任务白名单求交。 */
  @FunctionalInterface
  public interface ReadTools {
    /** 为当前分工构造独立的只读工具组。 */
    Map<String, AgentTool> buildReadOnlyCandidates(
        DelegatedInvocation invocation, String childId, ActiveRunHandle handle);
  }

  /**
   * 在父任务上创建只读委派工具。子任务只持有本次分工与本宿主明确授权的读取能力。
   *
   * @param invocation 当前父运行
   * @param reads 只读工具来源
   * @param executionResults 可选的超长结果持久化函数，入参依次为调用 ID 与结果正文
   * @return 供父 Agent 使用的委派工具
   */
  public AgentTool tool(
      DelegatedInvocation invocation,
      ReadTools reads,
      BiFunction<String, String, String> executionResults) {
    DelegatedOutcomeFinalizer finalizer =
        new DelegatedOutcomeFinalizer(tasks, executionResults, fence);
    DelegatedMeteredToolWrapper meteredWrapper =
        new DelegatedMeteredToolWrapper(tasks, budgets, fence, agentBlockingScheduler);
    DelegatedReadOnlyToolset toolset =
        new DelegatedReadOnlyToolset(
            reads, budgets, fence, agentBlockingScheduler, tracer, meteredWrapper);
    DelegatedChildRunner childRunner =
        new DelegatedChildRunner(
            tasks, fence, activeRuns, agentBlockingScheduler, tracer, toolset, finalizer);
    Map<String, Object> schema = DelegatedAssignmentCodec.buildInputSchema();
    ToolBase.Builder definition =
        ToolBase.builder()
            .name(AgentToolNames.DELEGATE_TASKS)
            .description(invocation.scope().getDescription())
            .readOnly(invocation.scope() == DelegatedScope.WORKSPACE)
            .inputSchema(schema);
    return new ToolBase(definition) {
      @Override
      public Mono<ToolResultBlock> callAsync(ToolCallParam call) {
        Mono<ToolResultBlock> work =
            Mono.defer(() -> execute(invocation, call, finalizer, childRunner))
                .subscribeOn(agentBlockingScheduler);
        if (invocation.scope() == DelegatedScope.WORKSPACE) {
          return Mono.firstWithSignal(
              invocation.control().cancelSignal().then(Mono.error(new CancellationException())),
              work);
        }
        return work;
      }
    };
  }

  private Mono<ToolResultBlock> execute(
      DelegatedInvocation invocation,
      ToolCallParam call,
      DelegatedOutcomeFinalizer finalizer,
      DelegatedChildRunner childRunner) {
    // 1. 核验父运行活跃并解码校验委派分工列表，随后在持久化层执行批次准入或幂等重放。
    DelegatedAssignmentCodec.ensureActive(fence, invocation);
    List<DelegatedAssignment> input = DelegatedAssignmentCodec.decode(call.getInput());
    String callId = call.getToolUseBlock() == null ? null : call.getToolUseBlock().getId();
    if (StringUtils.isBlank(callId)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    DelegatedTaskBatch batch = tasks.start(invocation.lease(), callId, input);
    if (!batch.started()) {
      List<DelegatedToolResultItem> replayed =
          batch.tasks().stream()
              .map(view -> finalizer.toReplayedItem(invocation.lease(), view))
              .toList();
      return Mono.just(DelegatedOutcomeFinalizer.toolResult(callId, replayed));
    }
    // 2. 在最大并发上限内并行执行所有运行中子任务，并按原始输入顺序汇聚结果返回给父模型。
    List<DelegatedTaskView> admitted = batch.tasks();
    return Flux.range(0, admitted.size())
        .flatMapSequential(
            index -> {
              DelegatedTaskView item = admitted.get(index);
              if (!DelegatedOutcomeFinalizer.RUNNING.equals(item.status())) {
                return Mono.just(finalizer.toReplayedItem(invocation.lease(), item));
              }
              return childRunner.run(invocation, callId, item, input.get(index));
            },
            DelegatedAssignment.MAX_BATCH)
        .collectList()
        .map(done -> DelegatedOutcomeFinalizer.toolResult(callId, done));
  }
}
