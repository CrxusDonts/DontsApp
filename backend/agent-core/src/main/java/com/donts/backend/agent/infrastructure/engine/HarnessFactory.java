package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining;
import com.donts.backend.agent.infrastructure.engine.RunBindings.Host;
import com.donts.backend.agent.infrastructure.engine.context.ContextCompactionMiddleware;
import com.donts.backend.agent.infrastructure.engine.observability.LangfuseAgentMiddleware;
import com.donts.backend.agent.infrastructure.engine.prompt.AgentPrompt;
import com.donts.backend.agent.infrastructure.engine.prompt.AgentPromptComposer;
import io.agentscope.core.model.ExecutionConfig;
import io.agentscope.core.model.Model;
import io.agentscope.core.permission.PermissionBehavior;
import io.agentscope.core.permission.PermissionContextState;
import io.agentscope.core.permission.PermissionContextState.Builder;
import io.agentscope.core.permission.PermissionMode;
import io.agentscope.core.permission.PermissionRule;
import io.agentscope.core.state.AgentStateStore;
import io.agentscope.core.tool.Toolkit;
import io.agentscope.harness.agent.HarnessAgent;
import io.agentscope.harness.agent.bus.WorkspaceAsyncToolRegistry;
import io.agentscope.harness.agent.bus.WorkspaceMessageBus;
import io.agentscope.harness.agent.filesystem.remote.RemoteFilesystem;
import io.agentscope.harness.agent.filesystem.remote.store.InMemoryStore;
import java.time.Duration;
import java.util.Objects;
import java.util.Set;

/**
 * 唯一的 HarnessAgent 装配工厂；正式运行路径强制以准入时冻结的 CapabilitySnapshot 为准，
 * 杜绝无快照的历史扩权重载，并在构建前后双重校验无隐式工具逃逸。
 */
public final class HarnessFactory {
  /** 框架隐式异步等待工具名，本适配层显式移除该能力。 */
  static final String WAIT_ASYNC = "wait_async_results";

  /** 出现未授权隐式工具或快照失配时的拒绝原因。 */
  static final String UNEXPECTED = "Unexpected implicit tools";

  private HarnessFactory() {}

  /**
   * 正式非沙箱任务装配入口（支持最外层 Langfuse 追踪中间件与任务内 L2 上下文自动压缩）。
   *
   * @param model 受控模型实例
   * @param state 租约隔离的状态存储
   * @param toolkit 已按快照过滤的业务工具箱
   * @param execution 预算、ACL 与轨迹中间件
   * @param compaction 任务内上下文自动压缩中间件，可为空
   * @param tracing Langfuse OTel 追踪中间件，可为空
   * @param snapshot 准入时冻结的能力快照
   * @param host 本轮宿主的授权目录
   * @return 已通过工具完整性校验的 HarnessAgent
   */
  public static HarnessAgent agent(
      Model model,
      AgentStateStore state,
      Toolkit toolkit,
      TaskExecutionMiddleware execution,
      ContextCompactionMiddleware compaction,
      LangfuseAgentMiddleware tracing,
      CapabilitySnapshot snapshot,
      Host host) {
    Objects.requireNonNull(snapshot, "CapabilitySnapshot is required");
    if (snapshot.sandboxEnabled() || !snapshot.toolNames().equals(toolkit.getToolNames())) {
      throw new IllegalStateException(UNEXPECTED);
    }
    HarnessAgent agent =
        configured(model, state, toolkit, execution, compaction, tracing, snapshot, host).build();
    return checked(agent, snapshot, Set.of());
  }

  /** 远端文件系统只在此统一装配完成后挂接；不能替换核心的权限、中间件或模型预算。 */
  static HarnessAgent.Builder configured(
      Model model,
      AgentStateStore state,
      Toolkit toolkit,
      TaskExecutionMiddleware execution,
      ContextCompactionMiddleware compaction,
      LangfuseAgentMiddleware tracing,
      CapabilitySnapshot snapshot,
      Host host) {
    String prompt =
        switch (host) {
          case CLOUD -> AgentPromptComposer.compose(snapshot);
          case LOCAL -> AgentPromptComposer.desktop(snapshot);
        };
    HarnessAgent.Builder builder =
        base(model, state, toolkit, snapshot.sandboxEnabled(), execution);
    if (tracing != null) {
      builder.middleware(tracing);
    }
    if (compaction != null) {
      builder.middleware(compaction);
    }
    return builder.permissionContext(permissions(snapshot)).middleware(execution).sysPrompt(prompt);
  }

  /** 移除 AgentScope 的隐式工具后，再对照本轮准入目录逐项核验。 */
  static HarnessAgent checked(HarnessAgent agent, CapabilitySnapshot snapshot, Set<String> remove) {
    agent.getToolkit().removeTool(WAIT_ASYNC);
    remove.forEach(agent.getToolkit()::removeTool);
    if (!agent.getToolkit().getToolNames().equals(snapshot.toolNames())) {
      agent.close();
      throw new IllegalStateException(UNEXPECTED);
    }
    return agent;
  }

  /** 将已核验的快照翻译成 SDK 权限：所有冻结工具统一放行 ALLOW，需要人工审批的动作在工具内落库后抛 ToolSuspendException 挂起。 */
  static PermissionContextState permissions(CapabilitySnapshot snapshot) {
    Builder permissions = PermissionContextState.builder().mode(PermissionMode.DONT_ASK);
    String ruleId = snapshot.sandboxEnabled() ? "server-task-sandbox-v1" : "server-owner-tools-v3";
    for (String name : snapshot.toolNames()) {
      PermissionRule rule = new PermissionRule(name, null, PermissionBehavior.ALLOW, ruleId);
      permissions.addAllowRule(name, rule);
    }
    return permissions.build();
  }

  static HarnessAgent.Builder base(
      Model model,
      AgentStateStore state,
      Toolkit toolkit,
      boolean sandbox,
      TaskExecutionMiddleware execution) {
    ExecutionBudgetRemaining remaining = execution == null ? null : execution.budget();
    ModelExecutionOptions options = execution == null ? null : execution.modelOptions();
    HarnessAgent.Builder builder =
        HarnessAgent.builder()
            .name("DontsApp")
            .agentId("dontsapp-personal-v1")
            .model(model)
            .journalEnabled(false)
            .stateStore(state)
            .toolkit(toolkit)
            .middleware(new ModelToolCatalog())
            .middleware(new ResponseLanguage())
            .maxIters(remaining == null ? (sandbox ? 30 : 12) : remaining.maxIterations())
            .maxRetries(1);
    ExecutionConfig modelExecution =
        ExecutionConfig.builder()
            .maxAttempts(1)
            .timeout(
                remaining == null
                    ? Duration.ofSeconds(90)
                    : options.requestDeadline(remaining.activeMillis()))
            .build();
    builder.modelExecutionConfig(modelExecution);
    PermissionContextState permissionContext =
        PermissionContextState.builder().mode(PermissionMode.DONT_ASK).build();
    if (!sandbox) {
      builder.disableFilesystemTools().disableShellTool();
    } else {
      builder.enablePendingToolRecovery(false);
      RemoteFilesystem coordination = new RemoteFilesystem(new InMemoryStore());
      builder.messageBus(new WorkspaceMessageBus(coordination, "/bus"));
      builder.asyncToolRegistry(new WorkspaceAsyncToolRegistry(coordination, "/async"));
    }
    return builder
        .permissionContext(permissionContext)
        .sysPrompt(AgentPrompt.CORE.text())
        .disableWebTools()
        .disableSubagents()
        .disableDynamicSubagents()
        .disableDynamicSkills()
        .disableDefaultWorkspaceSkills()
        .skillsEnabled(false)
        .disableToolsConfig()
        .disableWorkspaceContext()
        .disableAtPathExpansion()
        .disableMemoryTools()
        .disableMemoryHooks()
        .disableTranscript()
        .disableCompaction()
        .disableToolResultEviction()
        .enableAgentTracingLog(false);
  }
}
