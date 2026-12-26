package com.donts.backend.agent.infrastructure.engine.superagent;

import com.donts.backend.agent.application.task.dto.DelegatedAssignment;
import com.donts.backend.agent.infrastructure.engine.prompt.AgentPrompt;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Job;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Worker;
import io.agentscope.core.permission.PermissionBehavior;
import io.agentscope.core.permission.PermissionContextState;
import io.agentscope.core.permission.PermissionMode;
import io.agentscope.core.permission.PermissionRule;
import io.agentscope.core.state.InMemoryAgentStateStore;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.Toolkit;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableTypes.DelegationParent;
import io.agentscope.durable.DurableTypes.JobAction;
import io.agentscope.durable.DurableTypes.JobCommand;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.HarnessAdapter;
import io.agentscope.durable.HarnessContext;
import io.agentscope.durable.SessionBackend;
import io.agentscope.harness.agent.HarnessAgent;
import io.agentscope.harness.agent.filesystem.remote.RemoteFilesystem;
import io.agentscope.harness.agent.filesystem.remote.store.InMemoryStore;
import lombok.RequiredArgsConstructor;

/** 仅在官方 Worker 被领取时取得宿主授权，执行、检查点、流式中断与关闭由 AgentScope Adapter 处理。 */
@RequiredArgsConstructor
final class SuperAgentWorker implements HarnessAdapter {
  /** AsyncSubagent 的无参工厂只在同步构建时读取，异步模型与工具持有显式绑定。 */
  private static final ScopedValue<WorkerInvocation> CURRENT = ScopedValue.newInstance();

  /** 查询可信的父分工标识及提交已持久化的停止请求。 */
  private final SessionBackend backend;

  /** 宿主为本次后台执行重建资源。 */
  private final SuperAgentHost host;

  /** 官方注册的执行适配器。 */
  private final HarnessAdapter delegate;

  @Override
  public Capabilities capabilities() {
    return delegate.capabilities();
  }

  @Override
  public boolean supportsDelegationPolicy() {
    return delegate.supportsDelegationPolicy();
  }

  @Override
  public void execute(HarnessContext context) throws Exception {
    DelegationParent parent = context.initialFrame().turn().parent();
    if (parent == null || !parent.thread().session().equals(context.lease().session())) {
      throw new DurableException(DurableException.Code.INVALID, "Invalid reader parent");
    }
    Job job = SuperAgentJobs.identity(backend, parent.thread(), parent.executionId());
    String turnId = context.lease().turnId();
    // 任务可能在准入后、注册 Job 前就已被停止。此时不能打开模型或领取工具预算。
    if (!host.active(job)) {
      JobCommand cancel =
          new JobCommand("inactive:" + turnId, job.jobId(), JobAction.CANCEL, turnId, null);
      backend.commandJob(parent.thread(), cancel);
      return;
    }
    try (Worker worker = host.open(job, turnId)) {
      WorkerInvocation invocation = new WorkerInvocation(host, job, turnId, worker);
      ScopedValue.where(CURRENT, invocation)
          .call(
              () -> {
                delegate.execute(context);
                return null;
              });
    }
  }

  @Override
  public void settle(HarnessContext context, TurnStatus status, String error) throws Exception {
    delegate.settle(context, status, error);
  }

  static HarnessAgent.Builder builder() {
    WorkerInvocation invocation = CURRENT.get();
    Worker worker = invocation.worker();
    Toolkit toolkit = new Toolkit();
    PermissionContextState.Builder permissions =
        PermissionContextState.builder().mode(PermissionMode.DONT_ASK);
    for (AgentTool candidate : worker.tools()) {
      String name = candidate.getName();
      if (candidate.isReadOnly()
          && worker.scope().getAllowedTools().contains(name)
          && worker.allowedTools().contains(name)) {
        toolkit.registerTool(candidate);
        PermissionRule allow = new PermissionRule(name, null, PermissionBehavior.ALLOW, "reader");
        permissions.addAllowRule(name, allow);
      }
    }
    RemoteFilesystem isolated = new RemoteFilesystem(new InMemoryStore());
    PermissionContextState granted = permissions.build();
    return HarnessAgent.builder()
        .name("DontsAppReader")
        .agentId("donts-reader-v1")
        .model(worker.model())
        .maxRetries(1)
        .maxIters(DelegatedAssignment.MAX_ITERATIONS)
        .sysPrompt(AgentPrompt.DELEGATED_TASK.text())
        .toolkit(toolkit)
        .middleware(invocation)
        .permissionContext(granted)
        .stateStore(new InMemoryAgentStateStore())
        .abstractFilesystem(isolated)
        .disableFilesystemTools()
        .disableShellTool()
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
        .disableCompaction()
        .disableToolResultEviction()
        .enableAgentTracingLog(false);
  }
}
