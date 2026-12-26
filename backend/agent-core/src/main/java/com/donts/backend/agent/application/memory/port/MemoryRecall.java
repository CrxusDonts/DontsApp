package com.donts.backend.agent.application.memory.port;

import com.donts.backend.agent.application.task.dto.RunLease;

/** 只投影本轮允许注入的个人记忆。宿主未提供此能力时不创建记忆工作区。 */
@FunctionalInterface
public interface MemoryRecall {
  String recall(RunLease lease);
}
