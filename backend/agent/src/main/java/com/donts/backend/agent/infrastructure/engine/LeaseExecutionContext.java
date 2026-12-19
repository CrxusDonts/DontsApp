package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.execution.port.RunControl;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.port.StreamSink;
import com.donts.backend.agent.infrastructure.engine.checkpoint.FencedAgentStateStore;
import com.donts.backend.agent.infrastructure.sandbox.DemandSandbox;
import java.util.function.BooleanSupplier;
import lombok.Builder;

/**
 * 单次运行租约的流执行动态上下文，封装随任务/租约变化的输入、输出流、控制句柄与检查点存储。
 *
 * @param input 当前任务输入与冻结能力快照
 * @param stream 增量回答及事件边界输出汇聚器
 * @param control 租约存活与主动取消信号
 * @param session 本次租约可选的按需沙箱会话
 * @param guarded 带租约围栏的框架状态存储
 * @param visionSupported 当前绑定模型是否支持图像视觉输入
 */
@Builder
public record LeaseExecutionContext(
    RunInput input,
    StreamSink stream,
    RunControl control,
    DemandSandbox session,
    FencedAgentStateStore guarded,
    BooleanSupplier visionSupported) {}
