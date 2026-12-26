package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.skill.port.SkillMount;
import com.donts.backend.agent.application.skill.port.SkillRuntimePort;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.observability.MeasuredAgentTools;
import com.donts.backend.agent.infrastructure.engine.skill.SkillToolHandler;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.Toolkit;
import java.util.HashSet;
import java.util.Set;
import reactor.core.scheduler.Scheduler;

/** 一次运行一份，组合宿主工具和业务桥接工具。禁止 SDK 按同名覆盖已认证的处理器。 */
public final class RunToolRegistry {
  /** 本任务准入工具上限。 */
  private final CapabilitySnapshot snapshot;

  /** 已经注册的工具，独立于 SDK 的延迟发现状态。 */
  private final Set<String> registered = new HashSet<>();

  /** 构建后仍由 HarnessFactory 比对完整集合。 */
  private final Toolkit toolkit = new Toolkit();

  public RunToolRegistry(CapabilitySnapshot snapshot) {
    this.snapshot = snapshot;
  }

  public void add(AgentTool tool) {
    register(tool, true);
  }

  /** 云端与桌面共用相同的技能冻结和延迟加载流程，授权范围与服务由宿主提供。 */
  public void addDiscovery(
      RunLease lease,
      ToolSearch search,
      SkillRuntimePort skills,
      SkillMount mount,
      Scheduler blocking) {
    if (snapshot.toolNames().contains(AgentToolNames.TOOL_SEARCH)) {
      if (search == null) {
        throw new IllegalStateException("Tool search unavailable");
      }
      addAvailable(search.toolkit(lease, snapshot.toolNames(), snapshot.readOnly()));
    }
    if (snapshot.toolNames().contains(AgentToolNames.LOAD_SKILL)) {
      if (skills == null) {
        throw new IllegalStateException("AgentSkills unavailable for task with frozen skills");
      }
      add(
          new SkillToolHandler(
              skills, lease, snapshot.skills(), snapshot.sandboxEnabled(), mount, blocking));
    }
  }

  /** 一个宿主工具组可以提供多项能力，只取已准入的子集。 */
  void addAvailable(Toolkit source) {
    for (String name : source.getToolNames()) {
      if (snapshot.toolNames().contains(name)) {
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
    if (tool == null
        || !snapshot.toolNames().contains(tool.getName())
        || !registered.add(tool.getName())) {
      throw new IllegalStateException("Missing, unauthorized or duplicate tool");
    }
    toolkit.registerAgentTool(measure ? MeasuredAgentTools.wrap(tool) : tool);
  }

  public Toolkit toolkit() {
    return toolkit;
  }
}
