package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.context.ContextCompactionMiddleware;
import com.donts.backend.agent.infrastructure.engine.observability.LangfuseAgentMiddleware;
import com.donts.backend.agent.infrastructure.engine.sandbox.AdmissionSandboxFilesystem;
import com.donts.backend.agent.infrastructure.engine.sandbox.SandboxToolBindings;
import com.donts.backend.agent.infrastructure.sandbox.ManagedSandbox;
import io.agentscope.core.model.Model;
import io.agentscope.core.state.AgentStateStore;
import io.agentscope.core.tool.Toolkit;
import io.agentscope.harness.agent.HarnessAgent;
import java.util.HashSet;
import java.util.Objects;
import java.util.Set;

/** 远端沙箱专用文件系统与故障处理绑定。 */
public final class SandboxHarnessFactory {
  private SandboxHarnessFactory() {}

  /** 框架沙箱文件系统默认注入但已收口到 execute 的冗余检索工具名集合。 */
  private static final Set<String> REMOVED_SANDBOX_TOOLS =
      Set.of("list_files", "glob_files", "grep_files");

  /**
   * 正式沙箱任务装配入口（支持最外层 Langfuse 追踪、L2 上下文自动压缩与完整工具绑定配置）。
   *
   * @param model 受控模型实例
   * @param state 租约隔离的状态存储
   * @param toolkit 已按快照过滤的业务与工作区增强工具箱（不含 4 个文件系统工具）
   * @param execution 预算、ACL 与轨迹中间件
   * @param compaction 任务内上下文自动压缩中间件，可为空
   * @param tracing Langfuse OTel 追踪中间件，可为空
   * @param sandbox 按需创建的受围栏沙箱门面
   * @param bindingConfig 沙箱工具绑定配置（图片缩放、路径兜底懒挂、静默材料同步与 OTel 耗时记录）
   * @param snapshot 准入时冻结的能力快照
   * @return 已通过工具完整性校验与致命错误绑定的 HarnessAgent
   */
  public static HarnessAgent sandboxAgent(
      Model model,
      AgentStateStore state,
      Toolkit toolkit,
      TaskExecutionMiddleware execution,
      ContextCompactionMiddleware compaction,
      LangfuseAgentMiddleware tracing,
      ManagedSandbox sandbox,
      SandboxToolBindings.BindingConfig bindingConfig,
      CapabilitySnapshot snapshot) {
    Objects.requireNonNull(snapshot, "CapabilitySnapshot is required");
    // 1. 校验能力快照并确认预装业务工具集与 4 个远端文件系统工具严格互补，无多余或缺失。
    Set<String> expected = snapshot.toolNames();
    Set<String> beforeBuild = new HashSet<>(expected);
    beforeBuild.removeAll(AgentToolNames.SANDBOX_FILESYSTEM_NAMES);
    if (!snapshot.sandboxEnabled() || !beforeBuild.equals(toolkit.getToolNames())) {
      throw new IllegalStateException(HarnessFactory.UNEXPECTED);
    }
    // 2. 构建沙箱权限规则与远端文件系统适配，禁用一切宿主和隐式工具并移除 list/glob/grep 冗余工具。
    AdmissionSandboxFilesystem filesystem = new AdmissionSandboxFilesystem(sandbox);
    HarnessAgent agent =
        HarnessFactory.configured(
                model,
                state,
                toolkit,
                execution,
                compaction,
                tracing,
                snapshot,
                RunBindings.Host.CLOUD)
            .abstractFilesystem(filesystem)
            .build();
    filesystem.constructed();
    HarnessFactory.checked(agent, snapshot, REMOVED_SANDBOX_TOOLS);
    // 3. 将沙箱图片缩放、有界截断、技能路径兜底与致命故障锁存绑定至 4 个核心文件系统工具调用链。
    SandboxToolBindings.BindingConfig effectiveConfig =
        bindingConfig != null
            ? bindingConfig
            : SandboxToolBindings.BindingConfig.builder()
                .fatal(sandbox::recordFatal)
                .checkFatal(sandbox::throwIfFailed)
                .frozenSkills(snapshot.skills())
                .build();
    SandboxToolBindings.bind(agent.getToolkit(), effectiveConfig);
    return agent;
  }
}
