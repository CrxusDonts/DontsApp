package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.execution.port.ToolDispatchRegistry;
import com.donts.backend.agent.application.skill.port.SkillRuntimePort;
import com.donts.backend.agent.infrastructure.engine.approval.ApprovalResumption;
import com.donts.backend.agent.infrastructure.engine.approval.UserInputTools;
import com.donts.backend.agent.infrastructure.engine.contentedit.DiagramRenderTool;
import com.donts.backend.agent.infrastructure.engine.contentedit.DocumentAuthoringTools;
import com.donts.backend.agent.infrastructure.engine.delegation.cloud.DelegateTasksTool;
import com.donts.backend.agent.infrastructure.engine.mcp.McpCallToolHandler;
import com.donts.backend.agent.infrastructure.engine.sandbox.SandboxExecution;
import com.donts.backend.agent.infrastructure.engine.tavily.TavilyTools;
import lombok.Builder;

/**
 * 执行引擎流运行阶段装配所需的原生工具、工具桥接器、审批断点接续与沙箱执行能力集合。
 *
 * @param toolSearch 内置与外部工具的统一发现入口
 * @param mcpCallTool MCP 统一调用与授权申请工具
 * @param documentAuthoringTools 无状态文档读写与局部编辑工具
 * @param diagramRenderTool E2B 离线图表与 HTML 渲染自检工具
 * @param tavilyTools 按配置装配的精简联网工具
 * @param approvalResumption 将产品审批决议接回框架断点的恢复器
 * @param sandboxExecution 远端沙箱生命周期与作品交付执行器
 * @param agentSkills 运行期冻结技能读取与清单查询端口
 * @param userInputTools 原生 HITL 结构化确认工具
 * @param toolDispatcher 应用层统一工具调度目录端口
 * @param toolBridge 应用层工具到 AgentScope ToolBase 的桥接器
 * @param delegateTasks 按父运行权限与预算装配原生子 Agent 的工具
 * @param approvalHandler 审批及外部执行事件处理器
 */
@Builder
public record EngineToolset(
    ToolSearch toolSearch,
    McpCallToolHandler mcpCallTool,
    DocumentAuthoringTools documentAuthoringTools,
    DiagramRenderTool diagramRenderTool,
    TavilyTools tavilyTools,
    ApprovalResumption approvalResumption,
    SandboxExecution sandboxExecution,
    SkillRuntimePort agentSkills,
    UserInputTools userInputTools,
    ToolDispatchRegistry toolDispatcher,
    AgentScopeToolBridge toolBridge,
    DelegateTasksTool delegateTasks,
    AgentApprovalEventHandler approvalHandler) {}
