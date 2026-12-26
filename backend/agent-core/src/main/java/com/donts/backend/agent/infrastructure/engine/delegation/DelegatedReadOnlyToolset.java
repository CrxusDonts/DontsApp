package com.donts.backend.agent.infrastructure.engine.delegation;

import com.donts.backend.agent.application.task.dto.DelegatedAssignment;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.infrastructure.engine.delegation.ActiveDelegatedRunRegistry.ActiveRunHandle;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.agent.infrastructure.engine.observability.LangfuseAgentMiddleware;
import com.donts.backend.agent.infrastructure.engine.prompt.AgentPrompt;
import io.agentscope.core.ReActAgent;
import io.agentscope.core.message.Msg;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.ExecutionConfig;
import io.agentscope.core.model.GenerateOptions;
import io.agentscope.core.model.Model;
import io.agentscope.core.model.ToolSchema;
import io.agentscope.core.permission.PermissionBehavior;
import io.agentscope.core.permission.PermissionContextState;
import io.agentscope.core.permission.PermissionMode;
import io.agentscope.core.permission.PermissionRule;
import io.agentscope.core.state.InMemoryAgentStateStore;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.Toolkit;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CancellationException;
import lombok.RequiredArgsConstructor;
import reactor.core.publisher.Flux;
import reactor.core.scheduler.Scheduler;

/**
 * 负责装配派生子 Agent 的白名单只读工具集、权限上下文、{@link ReActAgent} 实例及带取消感知的模型代理。
 */
@RequiredArgsConstructor
final class DelegatedReadOnlyToolset {
  /**
   * 派生子 Agent 固定实例名，用于框架标识与追踪命名。
   */
  private static final String DELEGATE_AGENT_NAME = "DontsAppDelegate";

  /**
   * 用户手动单停子任务时向模型或工具流抛出的取消原因标识。
   */
  static final String CANCELLED_BY_USER_REASON = "delegated_cancelled_by_user";

  /** 子任务从所属宿主获取只读候选工具。 */
  private final DelegatedTaskEngine.ReadTools reads;

  /**
   * 父任务的工具调用总预算端口。
   */
  private final TaskBudgetStore budgets;

  /**
   * 确保子任务仍归属当前活跃父运行租约。
   */
  private final TaskFence fence;

  /**
   * 隔离 PostgreSQL 与工具阻塞 I/O 的有界调度器。
   */
  private final Scheduler agentBlockingScheduler;

  /**
   * Langfuse OTel 追踪门面。
   */
  private final AgentTracer tracer;

  /**
   * 子工具预算计量与单步轨迹包装器。
   */
  private final DelegatedMeteredToolWrapper meteredWrapper;

  /**
   * 构造只持有白名单只读工具、共享父预算模型及独立内存状态的原生子 {@link ReActAgent}。
   *
   * @param invocation 父调用上下文
   * @param childId 派生子任务 UUID
   * @param handle 进程内单停取消句柄
   * @param tracker 本次子流状态追踪器
   * @param childTimeout 子任务总超时上限
   * @return 装配完成的子 ReActAgent 实例
   */
  ReActAgent createChild(
      DelegatedInvocation invocation,
      String childId,
      ActiveRunHandle handle,
      DelegatedStreamTracker tracker,
      Duration childTimeout) {
    Toolkit toolkit = new Toolkit();
    Map<String, AgentTool> candidates = reads.buildReadOnlyCandidates(invocation, childId, handle);
    PermissionContextState.Builder permissions =
        PermissionContextState.builder().mode(PermissionMode.DONT_ASK);
    for (String name : invocation.scope().getAllowedTools()) {
      AgentTool source = candidates.get(name);
      if (invocation.snapshot().toolNames().contains(name)
          && source != null
          && name.equals(source.getName())
          && (invocation.scope() != DelegatedScope.WORKSPACE
              || source.isReadOnly() && !invocation.snapshot().askToolNames().contains(name))) {
        AgentTool metered = meteredWrapper.wrap(invocation, childId, handle, tracker, source);
        toolkit.registerTool(metered);
        PermissionRule rule =
            new PermissionRule(name, null, PermissionBehavior.ALLOW, "delegation");
        permissions.addAllowRule(name, rule);
      }
    }
    PermissionContextState permissionContext = permissions.build();
    Duration singleRequestTimeout =
        DelegatedAssignmentCodec.resolveRequestDeadline(budgets, invocation, childTimeout);
    ExecutionConfig modelExecution =
        ExecutionConfig.builder().maxAttempts(1).timeout(singleRequestTimeout).build();
    ReActAgent.Builder childBuilder =
        ReActAgent.builder()
            .name(DELEGATE_AGENT_NAME)
            .model(childModel(invocation, handle, invocation.childModel().apply(childId)))
            .sysPrompt(AgentPrompt.DELEGATED_TASK.text())
            .toolkit(toolkit)
            .permissionContext(permissionContext)
            .modelExecutionConfig(modelExecution)
            .maxIters(DelegatedAssignment.MAX_ITERATIONS)
            .stateStore(new InMemoryAgentStateStore());
    LangfuseAgentMiddleware tracing = tracer.middleware(DELEGATE_AGENT_NAME);
    if (tracing != null) {
      childBuilder.middleware(tracing);
    }
    return childBuilder.build();
  }

  private Model childModel(DelegatedInvocation invocation, ActiveRunHandle handle, Model model) {
    return new Model() {
      @Override
      public String getModelName() {
        return model.getModelName();
      }

      @Override
      public Flux<ChatResponse> stream(
          List<Msg> messages, List<ToolSchema> tools, GenerateOptions options) {
        return Flux.defer(
                () -> {
                  DelegatedAssignmentCodec.ensureActive(fence, invocation);
                  if (handle.isCancelled()) {
                    return Flux.error(new CancellationException(CANCELLED_BY_USER_REASON));
                  }
                  return model.stream(messages, tools, options);
                })
            .subscribeOn(agentBlockingScheduler);
      }
    };
  }
}
