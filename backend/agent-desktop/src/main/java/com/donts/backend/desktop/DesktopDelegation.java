package com.donts.backend.desktop;

import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.delegation.ActiveDelegatedRunRegistry.ActiveRunHandle;
import com.donts.backend.agent.infrastructure.engine.delegation.DelegatedInvocation;
import com.donts.backend.agent.infrastructure.engine.delegation.DelegatedScope;
import com.donts.backend.agent.infrastructure.engine.delegation.DelegatedTaskEngine;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.desktop.workspace.WorkspaceTools;
import io.agentscope.core.tool.AgentTool;
import java.nio.file.Path;
import java.util.Map;
import java.util.function.Consumer;
import java.util.function.Function;
import java.util.stream.Collectors;
import lombok.AccessLevel;
import lombok.NoArgsConstructor;
import reactor.core.scheduler.Schedulers;

/** 每轮只在父工具集注册一次。子任务使用同一模型账本与目录身份，不共享可写工作区实例。 */
@NoArgsConstructor(access = AccessLevel.PRIVATE)
final class DesktopDelegation {
  static AgentTool tool(
      LocalRun run,
      LocalModels models,
      CapabilitySnapshot snapshot,
      SelectedTaskModel model,
      Conversation.Grant grant,
      Consumer<DesktopChildReport> reports) {
    RunLease lease = run.lease();
    if (!lease.taskId().equals(snapshot.taskId())
        || lease.goalRevision() != snapshot.admissionGoalRevision()
        || !snapshot.toolNames().contains(AgentToolNames.DELEGATE_TASKS)
        || snapshot.askToolNames().contains(AgentToolNames.DELEGATE_TASKS)) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
    DesktopChildren children = new DesktopChildren(run, reports);
    run.setChildStopper(children::stop);
    DelegatedInvocation invocation =
        new DelegatedInvocation(
            lease,
            snapshot,
            run,
            id ->
                model.forDelegation(
                    request -> {
                      children.request(id, request);
                      models.onChildReceipt(request, usage -> children.receipt(id, request, usage));
                    }),
            LocalModels.OPTIONS,
            () -> false,
            DelegatedScope.WORKSPACE);
    return new DelegatedTaskEngine(
            children,
            models,
            run,
            children.getActive(),
            Schedulers.boundedElastic(),
            AgentTracer.noop())
        .tool(
            invocation,
            (context, id, handle) -> {
              children.beforeStart(id);
              return reads(run, grant, handle);
            },
            null);
  }

  private static Map<String, AgentTool> reads(
      LocalRun run, Conversation.Grant grant, ActiveRunHandle handle) {
    if (grant == null) {
      return Map.of();
    }
    // 每个子任务有自己的已读版本表，不会替父任务或兄弟任务满足修改前的先读条件。
    WorkspaceTools workspace =
        new WorkspaceTools(
            Path.of(grant.path()), () -> run.keepRunning() && !handle.isCancelled(), null, false);
    if (!workspace.matchesRoot(grant.identity())) {
      throw new DesktopFailure(DesktopFailure.UNAVAILABLE);
    }
    return workspace.tools().stream()
        .collect(Collectors.toUnmodifiableMap(AgentTool::getName, Function.identity()));
  }
}
