package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.execution.dto.DeliveryProgress;
import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.execution.dto.ToolOutcome;
import com.donts.backend.agent.application.execution.port.ToolDispatchRegistry;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.infrastructure.engine.context.ContextCompactionMiddleware;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.observability.LangfuseAgentMiddleware;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.event.RequireExternalExecutionEvent;
import io.agentscope.core.message.ContentBlock;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.Toolkit;
import io.agentscope.harness.agent.HarnessAgent;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.Function;

/**
 * 可信宿主只接入已获授权的能力。默认无工具、无审批服务、无沙箱，不能通过恢复补充授权。
 * 主循环、模型、消息顺序和中间件由 {@link AgentRuntime} 统一装配。
 */
@FunctionalInterface
public interface RunBindings {
  /** 由宿主选择，绝不从模型输出、用户消息或工具名推断。 */
  enum Host {
    /** 本机或嵌入进程，禁用框架隐含的文件与命令能力。 */
    LOCAL,
    /** 服务器已冻结的业务工具目录，可按准入结果使用远端沙箱。 */
    CLOUD
  }

  Host host();

  /** 按本轮的能力快照挂接工具。 */
  default void register(
      LeaseExecutionContext context,
      RunToolRegistry registry,
      AtomicReference<ToolOutcome.AwaitingDecision<?>> pending,
      AtomicReference<ToolOutcome.OutcomeUnknown<?>> unknown) {}

  /** 补充宿主的工作材料，历史和当前目标由核心依序写入。 */
  default void appendContext(RunInput input, List<Msg> messages, boolean first) {}

  /** 宿主只有同时支持暂停与按调用号恢复，才能接入需要审批的工具。 */
  default Optional<Approvals> approvals() {
    return Optional.empty();
  }

  /** 可选的业务工具调度器与共享防空转守卫。 */
  default Optional<ToolDispatchRegistry> dispatcher() {
    return Optional.empty();
  }

  /** 交付核验只由持有业务成品的宿主提供。 */
  default Optional<Function<String, DeliveryProgress>> deliveryCheck() {
    return Optional.empty();
  }

  /** 仅启用远端沙箱的回合提供已经授权的会话。 */
  default Optional<Sandbox> sandbox() {
    return Optional.empty();
  }

  /** 同一审批账本负责接收暂停通知和恢复原调用。 */
  interface Approvals {
    List<ContentBlock> receipts(RunLease lease, List<ToolUseBlock> calls, List<AgentTool> tools);

    void external(
        RequireExternalExecutionEvent event,
        RunLease lease,
        AtomicReference<EngineRunResult> paused,
        AtomicBoolean resolved);
  }

  /** 沙箱会话必须同时声明上下文、授权检查、健康检查和受控文件系统装配。 */
  interface Sandbox {
    void configure(RuntimeContext context);

    void beforeCheckpoint(RunLease lease);

    void checkHealthy();

    HarnessAgent harness(
        LeaseExecutionContext context,
        SelectedTaskModel model,
        Toolkit toolkit,
        TaskExecutionMiddleware execution,
        ContextCompactionMiddleware compaction,
        LangfuseAgentMiddleware tracing);
  }
}
