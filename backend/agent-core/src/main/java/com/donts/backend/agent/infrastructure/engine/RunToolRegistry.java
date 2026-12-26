package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.infrastructure.engine.observability.MeasuredAgentTools;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.Toolkit;
import java.util.HashSet;
import java.util.Set;

/** 一次运行一份，组合宿主工具和业务桥接工具。禁止 SDK 按同名覆盖已认证的处理器。 */
public final class RunToolRegistry {
  /** 本任务准入工具上限。 */
  private final Set<String> admitted;

  /** 已经注册的工具，独立于 SDK 的延迟发现状态。 */
  private final Set<String> registered = new HashSet<>();

  /** 构建后仍由 HarnessFactory 比对完整集合。 */
  private final Toolkit toolkit = new Toolkit();

  public RunToolRegistry(CapabilitySnapshot snapshot) {
    admitted = snapshot.toolNames();
  }

  public void add(AgentTool tool) {
    register(tool, true);
  }

  /** 一个宿主工具组可以提供多项能力，只取已准入的子集。 */
  void addAvailable(Toolkit source) {
    for (String name : source.getToolNames()) {
      if (admitted.contains(name)) {
        add(source.getTool(name));
      }
    }
  }

  /** 应用调度器自行计时，不重复包裹。 */
  void addDispatched(Toolkit source) {
    for (String name : source.getToolNames()) {
      register(source.getTool(name), false);
    }
  }

  private void register(AgentTool tool, boolean measure) {
    if (tool == null || !admitted.contains(tool.getName()) || !registered.add(tool.getName())) {
      throw new IllegalStateException("Missing, unauthorized or duplicate tool");
    }
    toolkit.registerAgentTool(measure ? MeasuredAgentTools.wrap(tool) : tool);
  }

  public Toolkit toolkit() {
    return toolkit;
  }
}
