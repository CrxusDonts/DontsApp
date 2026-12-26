package com.donts.backend.agent.infrastructure.engine.durable.cloud;

import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.infrastructure.engine.checkpoint.DurableCheckpoint;
import io.agentscope.core.state.AgentStateStore;
import io.agentscope.durable.HarnessContext;

/** 在同步构建阶段向云端引擎传递框架上下文。 */
public final class CloudCheckpoint {
  private CloudCheckpoint() {}

  /** 为当前运行装配独立的原生状态，不在进程内长期保留用户会话。 */
  @FunctionalInterface
  public interface Factory {
    AgentStateStore open(RunLease lease);
  }

  /** 调用入口只负责把框架上下文交给同步的引擎装配逻辑，不依赖响应式线程继承。 */
  private static final ScopedValue<HarnessContext> CURRENT = ScopedValue.newInstance();

  static void run(HarnessContext context, Runnable action) {
    ScopedValue.where(CURRENT, context).run(action);
  }

  static AgentStateStore open(RunLease lease) {
    return new DurableCheckpoint(CURRENT.get(), lease);
  }
}
