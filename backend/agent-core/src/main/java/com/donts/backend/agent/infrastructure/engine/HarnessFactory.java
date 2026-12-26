package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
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
import java.util.HashSet;
import java.util.Optional;
import java.util.Set;

/**
 * 所有宿主在这里构建 HarnessAgent。装配前核对业务工具，框架补入文件工具后再次核对完整目录。
 */
public final class HarnessFactory {
  /** 框架隐式异步等待工具名，本适配层显式移除该能力。 */
  static final String WAIT_ASYNC = "wait_async_results";

  /** 出现未授权隐式工具或快照失配时的拒绝原因。 */
  static final String UNEXPECTED = "Unexpected implicit tools";

  /** 远端沙箱只开放四项文件系统工具，其他检索统一使用 execute。 */
  private static final Set<String> IMPLICIT_SEARCH =
      Set.of("list_files", "glob_files", "grep_files");

  private HarnessFactory() {}

  /**
   * 为普通任务和已授权远端沙箱绑定同一套受控模型、中间件与审批策略。
   *
   * @param model 受控模型实例
   * @param state 租约隔离的状态存储
   * @param toolkit 已按快照过滤的业务工具箱
   * @param execution 预算、ACL 与轨迹中间件
   * @param compaction 任务内上下文自动压缩中间件，可为空
   * @param tracing Langfuse OTel 追踪中间件，可为空
   * @param snapshot 准入时冻结的能力快照
   * @param host 本轮宿主的授权目录
   * @param sandbox 仅允许云端提供的文件环境和同步钩子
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
      Host host,
      Optional<RunBindings.Sandbox> sandbox) {
    if (snapshot.sandboxEnabled() != sandbox.isPresent()
        || (sandbox.isPresent() && host != Host.CLOUD)) {
      throw new IllegalStateException(UNEXPECTED);
    }
    Set<String> expected = new HashSet<>(snapshot.toolNames());
    if (sandbox.isPresent()) {
      expected.removeAll(AgentToolNames.SANDBOX_FILESYSTEM_NAMES);
    }
    if (!expected.equals(toolkit.getToolNames())) {
      throw new IllegalStateException(UNEXPECTED);
    }
    HarnessAgent.Builder builder =
        configured(model, state, toolkit, execution, compaction, tracing, snapshot, host);
    Optional<AdmissionSandboxFilesystem> files =
        sandbox.map(
            remote -> {
              execution.onSandboxBatchComplete(remote.afterBatch());
              return new AdmissionSandboxFilesystem(remote.environment());
            });
    files.ifPresent(builder::abstractFilesystem);
    HarnessAgent agent = builder.build();
    try {
      files.ifPresent(AdmissionSandboxFilesystem::constructed);
      Toolkit built = agent.getToolkit();
      built.removeTool(WAIT_ASYNC);
      sandbox.ifPresent(
          remote -> {
            IMPLICIT_SEARCH.forEach(built::removeTool);
            remote.bindFiles().accept(built);
          });
      if (!built.getToolNames().equals(snapshot.toolNames())) {
        throw new IllegalStateException(UNEXPECTED);
      }
      return agent;
    } catch (RuntimeException | Error failure) {
      agent.close();
      throw failure;
    }
  }

  /** 远端文件系统只在此统一装配完成后挂接；不能替换核心的权限、中间件或模型预算。 */
  private static HarnessAgent.Builder configured(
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
