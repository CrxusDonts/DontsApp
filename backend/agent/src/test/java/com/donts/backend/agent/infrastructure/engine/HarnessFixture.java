package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.infrastructure.engine.sandbox.SandboxToolBindings;
import com.donts.backend.agent.infrastructure.sandbox.ManagedSandbox;
import io.agentscope.core.model.Model;
import io.agentscope.core.state.AgentStateStore;
import io.agentscope.core.tool.ToolCallParam;
import io.agentscope.core.tool.Toolkit;
import io.agentscope.harness.agent.HarnessAgent;
import java.util.Optional;
import java.util.function.Consumer;

/** 仅在隔离测试中省略宿主能力和外部服务。 */
public final class HarnessFixture {
  private HarnessFixture() {}

  public static HarnessAgent empty(
      Model model, AgentStateStore state, TaskExecutionMiddleware execution) {
    var builder = HarnessFactory.base(model, state, new Toolkit(), false, execution);
    if (execution != null) {
      builder.middleware(execution);
    }
    var agent = builder.build();
    agent.getToolkit().removeTool(HarnessFactory.WAIT_ASYNC);
    if (!agent.getToolkit().getToolNames().isEmpty()) {
      agent.close();
      throw new IllegalStateException(HarnessFactory.UNEXPECTED);
    }
    return agent;
  }

  public static HarnessAgent cloud(
      Model model,
      AgentStateStore state,
      Toolkit toolkit,
      TaskExecutionMiddleware execution,
      CapabilitySnapshot snapshot) {
    return HarnessFactory.agent(
        model,
        state,
        toolkit,
        execution,
        null,
        null,
        snapshot,
        RunBindings.Host.CLOUD,
        Optional.empty());
  }

  public static HarnessAgent sandbox(
      Model model,
      AgentStateStore state,
      Toolkit toolkit,
      TaskExecutionMiddleware execution,
      ManagedSandbox sandbox,
      Consumer<ToolCallParam> beforeSandboxIo,
      CapabilitySnapshot snapshot) {
    var config =
        SandboxToolBindings.BindingConfig.builder()
            .beforeSandboxIo(beforeSandboxIo)
            .fatal(sandbox::recordFatal)
            .checkFatal(sandbox::throwIfFailed)
            .frozenSkills(snapshot.skills())
            .build();
    var remote =
        RunBindings.Sandbox.builder()
            .environment(sandbox)
            .workspace(new Toolkit())
            .beforeCheckpoint(() -> {})
            .checkHealthy(sandbox::throwIfFailed)
            .afterBatch(() -> {})
            .bindFiles(files -> SandboxToolBindings.bind(files, config))
            .build();
    return HarnessFactory.agent(
        model,
        state,
        toolkit,
        execution,
        null,
        null,
        snapshot,
        RunBindings.Host.CLOUD,
        Optional.of(remote));
  }
}
