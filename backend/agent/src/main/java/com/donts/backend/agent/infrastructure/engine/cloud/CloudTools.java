package com.donts.backend.agent.infrastructure.engine.cloud;

import com.donts.backend.agent.application.mcp.cloud.port.ExternalActionStore;
import com.donts.backend.agent.application.skill.port.SkillRuntimePort;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.LeaseExecutionContext;
import com.donts.backend.agent.infrastructure.engine.RunToolRegistry;
import com.donts.backend.agent.infrastructure.engine.ToolSearch;
import com.donts.backend.agent.infrastructure.engine.approval.UserInputTools;
import com.donts.backend.agent.infrastructure.engine.contentedit.DiagramRenderTool;
import com.donts.backend.agent.infrastructure.engine.contentedit.DocumentAuthoringTools;
import com.donts.backend.agent.infrastructure.engine.delegation.cloud.DelegateTasksTool;
import com.donts.backend.agent.infrastructure.engine.mcp.cloud.McpCallToolHandler;
import com.donts.backend.agent.infrastructure.engine.tavily.TavilyTools;
import com.donts.backend.agent.infrastructure.sandbox.DemandSandbox;
import io.agentscope.core.tool.Toolkit;
import java.util.Set;
import java.util.function.BooleanSupplier;
import lombok.Builder;
import lombok.NonNull;
import org.springframework.stereotype.Component;
import reactor.core.scheduler.Scheduler;

/**
 * 云端工具提供者由宿主装配一次。每次运行都按冻结授权新建框架工具，调用闭包只绑定当前租约。
 *
 * @param toolSearch 工具发现
 * @param mcpCallTool MCP 工具
 * @param externalActions 需审批的外部操作账本
 * @param documentAuthoringTools 工作区文档
 * @param diagramRenderTool 图表与 HTML 渲染
 * @param tavilyTools 网络检索
 * @param agentSkills 冻结技能目录
 * @param userInputTools 结构化确认
 * @param toolBridge 业务工具调度入口
 * @param delegateTasks 后台分工
 */
@Builder
@Component
public record CloudTools(
    @NonNull ToolSearch toolSearch,
    @NonNull McpCallToolHandler mcpCallTool,
    @NonNull ExternalActionStore externalActions,
    @NonNull DocumentAuthoringTools documentAuthoringTools,
    @NonNull DiagramRenderTool diagramRenderTool,
    @NonNull TavilyTools tavilyTools,
    @NonNull SkillRuntimePort agentSkills,
    @NonNull UserInputTools userInputTools,
    @NonNull AgentScopeToolBridge toolBridge,
    @NonNull DelegateTasksTool delegateTasks) {
  void register(
      LeaseExecutionContext context,
      RunToolRegistry registry,
      DemandSandbox session,
      Scheduler blocking) {
    RunInput input = context.input();
    RunLease lease = input.lease();
    CapabilitySnapshot snapshot = input.capabilities();
    Set<String> names = snapshot.toolNames();
    BooleanSupplier active = context.control()::keepRunning;
    if (names.contains(AgentToolNames.READ_DOC)
        || names.contains(AgentToolNames.WRITE_DOC)
        || names.contains(AgentToolNames.EDIT_DOC)) {
      registry.addAvailable(
          documentAuthoringTools.toolkit(
              lease,
              active,
              snapshot.approvalMode(),
              snapshot.documentDraft(),
              session,
              context.visionSupported()));
    }
    if (names.contains(AgentToolNames.RENDER_DIAGRAM)) {
      registry.addAvailable(
          diagramRenderTool.toolkit(lease, active, session, context.visionSupported()));
    }
    if (names.contains(AgentToolNames.MCP_CALL)) {
      registry.addAvailable(mcpCallTool.toolkit(lease, snapshot.approvalMode(), externalActions));
    }
    if (names.contains(AgentToolNames.WEB_SEARCH) || names.contains(AgentToolNames.WEB_FETCH)) {
      registry.addAvailable(tavilyTools.toolkit(lease, active));
    }
    registry.addDiscovery(lease, toolSearch, agentSkills, session, blocking);
    if (names.contains(UserInputTools.ASK_USER)) {
      registry.add(userInputTools.toolkit(lease).getTool(UserInputTools.ASK_USER));
    }
    Toolkit dispatched = new Toolkit();
    toolBridge.attach(dispatched, lease, snapshot, context.control(), session);
    registry.addDispatched(dispatched);
    if (names.contains(AgentToolNames.DELEGATE_TASKS)) {
      registry.add(delegateTasks.tool(lease));
    }
  }
}
