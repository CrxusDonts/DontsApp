package com.donts.backend.desktop;

import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.common.validation.RelativePath;
import com.donts.backend.desktop.Conversation.Step;
import com.donts.backend.desktop.DesktopEngine.Binding;
import com.donts.backend.desktop.workspace.WorkspaceTools;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolResultState;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.ToolBase;
import io.agentscope.core.tool.ToolCallParam;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CancellationException;
import java.util.function.BooleanSupplier;
import lombok.RequiredArgsConstructor;
import reactor.core.publisher.Mono;
import reactor.core.scheduler.Schedulers;

/** 每个本机 Worker 拥有独立的已读版本表。父轮或兄弟不能据此取得编辑权。 */
@RequiredArgsConstructor
final class DesktopChildReads {
  /** 父任务的冻结能力和用量账本。 */
  private final Binding binding;

  /** 独立的任务归属。 */
  private final String childId;

  /** 当前后台分工是否仍持有原始授权。 */
  private final BooleanSupplier active;

  static List<AgentTool> open(
      Binding task, Conversation.Grant grant, String id, BooleanSupplier active) {
    if (grant == null) {
      return List.of();
    }
    WorkspaceTools workspace =
        new WorkspaceTools(Path.of(grant.path()), active, null, WorkspaceTools.CommandMode.NONE);
    if (!workspace.matchesRoot(grant.identity())) {
      throw new DesktopFailure(DesktopFailure.UNAVAILABLE);
    }
    DesktopChildReads reads = new DesktopChildReads(task, id, active);
    return workspace.tools().stream()
        .filter(AgentTool::isReadOnly)
        .filter(tool -> !task.snapshot().askToolNames().contains(tool.getName()))
        .map(reads::wrap)
        .toList();
  }

  private AgentTool wrap(AgentTool tool) {
    ToolBase.Builder definition =
        ToolBase.builder()
            .name(tool.getName())
            .description(tool.getDescription())
            .readOnly(true)
            .inputSchema(tool.getParameters());
    return new ToolBase(definition) {
      @Override
      public Mono<ToolResultBlock> callAsync(ToolCallParam call) {
        return Mono.defer(() -> execute(tool, call)).subscribeOn(Schedulers.boundedElastic());
      }
    };
  }

  private Mono<ToolResultBlock> execute(AgentTool tool, ToolCallParam call) {
    if (!active.getAsBoolean()) {
      return Mono.error(new CancellationException());
    }
    String name = tool.getName();
    String id = childId + ":" + call.getToolUseBlock().getId();
    LocalRun run = binding.run();
    binding
        .models()
        .reserveTool(
            run.lease(),
            name,
            id,
            DigestUtils.sha256Hex(JsonUtils.toCanonicalJson(call.getInput())),
            false,
            false);
    Step step = new Step(name, path(call.getInput().get("path")), Conversation.RUNNING);
    int index;
    synchronized (run) {
      index = run.child(childId).steps().size();
      run.updateChild(
          childId,
          c -> {
            List<Step> steps = new ArrayList<>(c.steps());
            steps.add(step);
            return c.toBuilder().steps(steps).build();
          });
    }
    return tool.callAsync(call)
        .doOnNext(result -> finish(index, result.getState() != ToolResultState.ERROR))
        .doOnError(error -> finish(index, false));
  }

  private void finish(int index, boolean ok) {
    binding
        .run()
        .updateChild(
            childId,
            c -> {
              if (!c.running()) {
                return c;
              }
              List<Step> steps = new ArrayList<>(c.steps());
              Step step = steps.get(index);
              steps.set(
                  index,
                  new Step(
                      step.tool(), step.path(), ok ? Conversation.COMPLETED : Conversation.FAILED));
              return c.toBuilder().steps(steps).build();
            });
  }

  private static String path(Object value) {
    try {
      return value instanceof String name && !".".equals(name) ? RelativePath.normalize(name) : ".";
    } catch (IllegalArgumentException invalid) {
      return null;
    }
  }
}
