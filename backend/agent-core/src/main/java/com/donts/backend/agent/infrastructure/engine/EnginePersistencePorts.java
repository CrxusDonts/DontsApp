package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.execution.port.ExecutionRecorder;
import com.donts.backend.agent.application.memory.port.MemoryRecall;
import com.donts.backend.agent.application.task.port.AnswerControl;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import java.util.Objects;
import lombok.Builder;
import reactor.core.scheduler.Scheduler;
import reactor.core.scheduler.Schedulers;

/**
 * 执行引擎流运行阶段共享的持久化端口、有界阻塞调度器与追踪基础设施集合。
 *
 * @param personalMemory 个人长期记忆存储端口
 * @param fence 任务租约围栏端口
 * @param budgets 任务预算查询、预留与结算端口
 * @param history 任务阶段进展与执行轨迹存储端口
 * @param streams 按运行租约管理流提交与重试边界
 * @param agentBlockingScheduler 隔离阻塞模型与工具调用的有界调度器
 * @param tracer Langfuse OTel 追踪门面
 */
@Builder
public record EnginePersistencePorts(
    MemoryRecall personalMemory,
    TaskFence fence,
    TaskBudgetStore budgets,
    ExecutionRecorder history,
    AnswerControl streams,
    Scheduler agentBlockingScheduler,
    AgentTracer tracer) {
  public EnginePersistencePorts {
    Objects.requireNonNull(fence, "fence");
    Objects.requireNonNull(budgets, "budgets");
    Objects.requireNonNull(history, "history");
    Objects.requireNonNull(streams, "streams");
    agentBlockingScheduler =
        agentBlockingScheduler == null ? Schedulers.boundedElastic() : agentBlockingScheduler;
    tracer = tracer == null ? AgentTracer.noop() : tracer;
  }
}
