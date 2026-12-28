package com.donts.backend.agent.local;

import com.donts.backend.agent.local.Conversation.Step;
import com.donts.backend.agent.local.LocalEngine.Binding;
import com.donts.backend.agent.local.workspace.WorkspaceTools;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.common.validation.RelativePath;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolResultState;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.ToolBase;
import io.agentscope.core.tool.ToolCallParam;
import java.nio.file.Path;
import java.util.List;
import java.util.concurrent.CancellationException;
import java.util.function.BooleanSupplier;
import lombok.RequiredArgsConstructor;
import reactor.core.publisher.Mono;
import reactor.core.scheduler.Schedulers;

/** 每个本机 Worker 拥有独立的已读版本表。父轮或兄弟不能据此取得编辑权。 */
@RequiredArgsConstructor
final class LocalChildReads {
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
      throw new LocalFailure(LocalFailure.UNAVAILABLE);
    }
    LocalChildReads reads = new LocalChildReads(task, id, active);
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
            false);
    Step step = new Step(id, name, path(call.getInput().get("path")), Conversation.RUNNING);
    LocalChildren children = run.children();
    int index = children.startRead(childId, step);
    long startedNanos = System.nanoTime();
    return tool.callAsync(call)
        .doOnNext(
            result ->
                children.finishRead(
                    childId,
                    index,
                    result.getState() != ToolResultState.ERROR,
                    Math.max(0L, (System.nanoTime() - startedNanos) / 1_000_000)))
        .doOnError(
            error ->
                children.finishRead(
                    childId,
                    index,
                    false,
                    Math.max(0L, (System.nanoTime() - startedNanos) / 1_000_000)));
  }

  private static String path(Object value) {
    try {
      return value instanceof String name && !".".equals(name) ? RelativePath.normalize(name) : ".";
    } catch (IllegalArgumentException invalid) {
      return null;
    }
  }
}
