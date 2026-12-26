package com.donts.backend.agent.infrastructure.engine.delegation;

import com.donts.backend.agent.application.execution.port.RunControl;
import com.donts.backend.agent.application.material.ExecutionResults;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.DelegatedTaskStore;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.infrastructure.engine.contentedit.DocumentAuthoringTools;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.agent.infrastructure.engine.research.UnifiedReadRefTool;
import com.donts.backend.agent.infrastructure.engine.research.UnifiedSearchTool;
import io.agentscope.core.ReActAgent;
import io.agentscope.core.model.Model;
import io.agentscope.core.tool.AgentTool;
import java.time.Duration;
import java.util.Objects;
import java.util.function.BooleanSupplier;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;
import reactor.core.scheduler.Scheduler;

/**
 * 以同一父运行内的原生 AgentScope {@link ReActAgent#streamEvents} 直驱有限并行只读子 Agent，
 * 完整记录按步轨迹、关联冻结材料、防静默截断引用与运行中单停控制。
 */
@Component
@RequiredArgsConstructor
public class DelegateTasksTool {
  /**
   * 子任务准入、轨迹落库与终态存储端口。
   */
  private final DelegatedTaskStore tasks;

  /**
   * 统一只读检索工具（search）。
   */
  private final UnifiedSearchTool unifiedSearch;

  /**
   * 只读文档读取工具来源（仅取 read_doc，绝不暴露写入）。
   */
  private final DocumentAuthoringTools documentAuthoring;

  /**
   * 统一只读引用分页读取工具（read_ref）。
   */
  private final UnifiedReadRefTool unifiedReadRef;

  /**
   * 超长子任务产出的完整正文持久化入口。
   */
  private final ExecutionResults executionResults;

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

  /**
   * 使用默认模型执行选项构造父模型可调用的并行委派工具。
   *
   * @param lease 当前父运行租约
   * @param snapshot 冻结的能力快照
   * @param control 父运行取消与截止控制
   * @param model 共享父预算的派生模型实例
   * @return AgentScope 工具定义
   */
  public AgentTool tool(
      RunLease lease, CapabilitySnapshot snapshot, RunControl control, Model model) {
    return tool(lease, snapshot, control, model, ModelExecutionOptions.defaults());
  }

  /**
   * 构造父模型可调用的并行委派工具，并透传当前模型执行超时选项以计算子任务动态超时边界。
   *
   * @param lease 当前父运行租约
   * @param snapshot 冻结的能力快照
   * @param control 父运行取消与截止控制
   * @param model 共享父预算的派生模型实例
   * @param modelOptions 当前预算周期的模型执行选项
   * @return AgentScope 工具定义
   */
  public AgentTool tool(
      RunLease lease,
      CapabilitySnapshot snapshot,
      RunControl control,
      Model model,
      ModelExecutionOptions modelOptions) {
    return tool(lease, snapshot, control, model, modelOptions, () -> false);
  }

  /**
   * 构造父模型可调用的并行委派工具，并透传模型执行超时选项与当前会话视觉能力。
   *
   * @param lease 当前父运行租约
   * @param snapshot 冻结的能力快照
   * @param control 父运行取消与截止控制
   * @param model 共享父预算的派生模型实例
   * @param modelOptions 当前预算周期的模型执行选项
   * @param visionSupported 当前会话模型是否支持图片输入
   * @return AgentScope 工具定义
   */
  public AgentTool tool(
      RunLease lease,
      CapabilitySnapshot snapshot,
      RunControl control,
      Model model,
      ModelExecutionOptions modelOptions,
      BooleanSupplier visionSupported) {
    ModelExecutionOptions resolvedOptions =
        Objects.requireNonNullElse(modelOptions, ModelExecutionOptions.defaults());
    BooleanSupplier resolvedVision = visionSupported == null ? () -> false : visionSupported;
    DelegatedInvocation invocation =
        new DelegatedInvocation(
            lease,
            snapshot,
            control,
            id -> model,
            resolvedOptions,
            resolvedVision,
            DelegatedScope.KNOWLEDGE);
    CloudDelegatedReadTools reads =
        new CloudDelegatedReadTools(
            unifiedSearch, documentAuthoring, unifiedReadRef, agentBlockingScheduler);
    return new DelegatedTaskEngine(
            tasks, budgets, fence, activeRuns, agentBlockingScheduler, tracer)
        .tool(
            invocation,
            reads,
            executionResults == null
                ? null
                : (id, text) -> executionResults.store(lease, id, text));
  }

  static Duration timeout(RunControl control, ModelExecutionOptions modelOptions) {
    return DelegatedAssignmentCodec.timeout(control, modelOptions);
  }

  static String extractMaterialId(String toolName, String rawOutput) {
    return DelegatedMeteredToolWrapper.extractMaterialId(toolName, rawOutput);
  }
}
