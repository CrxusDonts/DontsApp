package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.execution.port.RunControl;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.port.StreamSink;
import com.donts.backend.agent.infrastructure.engine.checkpoint.FencedAgentStateStore;
import java.util.Optional;
import java.util.function.BooleanSupplier;
import lombok.Builder;
import lombok.NonNull;

/**
 * 单次运行租约的流执行动态上下文，封装随任务/租约变化的输入、输出流、控制句柄与检查点存储。
 *
 * @param input 当前任务输入与冻结能力快照
 * @param stream 增量回答及事件边界输出汇聚器
 * @param control 租约存活与主动取消信号
 * @param guarded 带租约围栏的框架状态存储
 * @param sandbox 本次准入的远端沙箱绑定。模型循环不能自行申请资源
 * @param visionSupported 当前绑定模型是否支持图像视觉输入
 */
@Builder
public record LeaseExecutionContext(
    RunInput input,
    StreamSink stream,
    RunControl control,
    FencedAgentStateStore guarded,
    @NonNull Optional<RunBindings.Sandbox> sandbox,
    @NonNull BooleanSupplier visionSupported) {}
