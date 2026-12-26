package com.donts.backend.agent.infrastructure.engine;

import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.harness.agent.filesystem.sandbox.SandboxBackedFilesystem;
import io.agentscope.harness.agent.sandbox.Sandbox;
import java.util.Objects;

/** 框架构造期的宿主工作区探测不得触发远程沙箱；构造后恢复实际文件访问。 */
final class AdmissionSandboxFilesystem extends SandboxBackedFilesystem {
  /** 构造阶段的 AGENTS.md 探测只用于框架日志，不是模型的文件读取。 */
  private volatile boolean constructing = true;

  AdmissionSandboxFilesystem(Sandbox sandbox) {
    super.setSandbox(Objects.requireNonNull(sandbox));
  }

  void constructed() {
    constructing = false;
  }

  @Override
  public boolean exists(RuntimeContext context, String path) {
    if (constructing && "AGENTS.md".equals(path)) {
      return false;
    }
    return super.exists(context, path);
  }

  @Override
  public synchronized void clearSandboxIfCurrent(Sandbox expected) {
    // 框架借用本轮环境，实际关闭时机由云端宿主决定。
  }
}
