package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.execution.dto.ToolOutcome;
import com.donts.backend.agent.application.execution.port.ToolDispatchRegistry;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.infrastructure.engine.context.ContextCompactionMiddleware;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.observability.LangfuseAgentMiddleware;
import io.agentscope.core.event.RequireExternalExecutionEvent;
import io.agentscope.core.message.Msg;
import io.agentscope.core.state.AgentStateStore;
import io.agentscope.core.tool.Toolkit;
import io.agentscope.harness.agent.HarnessAgent;
import java.util.List;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.Consumer;

/** 每次运行的宿主依赖。云端和桌面共用 LeaseStream 和 AgentScopeLoop。 */
public interface RunBindings {
  void register(
      RunToolRegistry registry,
      SelectedTaskModel model,
      AtomicReference<ToolOutcome.AwaitingDecision<?>> pending,
      AtomicReference<ToolOutcome.OutcomeUnknown<?>> unknown);

  HarnessAgent openHarness(
      SelectedTaskModel model,
      Toolkit toolkit,
      TaskExecutionMiddleware execution,
      ContextCompactionMiddleware compaction,
      LangfuseAgentMiddleware tracing);

  List<Msg> resume(
      RunLease lease, AgentStateStore state, List<Msg> fallback, Consumer<List<Msg>> onRestore);

  void external(
      RequireExternalExecutionEvent event,
      RunLease lease,
      AtomicReference<EngineRunResult> paused,
      AtomicBoolean resolved);

  default ToolDispatchRegistry dispatcher() {
    return null;
  }

  /** 远端宿主在消费每个事件前检查沙箱故障。 */
  default void checkHealthy() {}
}
