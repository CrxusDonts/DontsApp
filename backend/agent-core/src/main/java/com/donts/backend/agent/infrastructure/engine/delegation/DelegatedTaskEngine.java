package com.donts.backend.agent.infrastructure.engine.delegation;

import com.donts.backend.agent.application.task.dto.DelegatedAssignment;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.ToolBase;
import io.agentscope.core.tool.ToolCallParam;
import java.util.List;
import java.util.Map;
import java.util.function.BiFunction;
import lombok.AccessLevel;
import lombok.NoArgsConstructor;
import org.apache.commons.lang3.StringUtils;
import reactor.core.publisher.Mono;
import reactor.core.scheduler.Scheduler;

/** 两端共用的后台委派入口。按模型调用号幂等交接给宿主，仅返回已持久化的分工回执。 */
@NoArgsConstructor(access = AccessLevel.PRIVATE)
public final class DelegatedTaskEngine {

  /** 校验分工并按原顺序返回回执，实际执行和完成通知由 AgentScope Job 负责。 */
  public static AgentTool tool(
      DelegatedScope scope,
      Scheduler scheduler,
      BiFunction<String, List<DelegatedAssignment>, List<DelegatedTaskView>> start) {
    ToolBase.Builder definition =
        ToolBase.builder()
            .name(AgentToolNames.DELEGATE_TASKS)
            .description(scope.getDescription())
            .readOnly(scope == DelegatedScope.WORKSPACE)
            .inputSchema(DelegatedAssignmentCodec.buildInputSchema());
    return new ToolBase(definition) {
      @Override
      public Mono<ToolResultBlock> callAsync(ToolCallParam call) {
        return Mono.deferContextual(
                ctx ->
                    Mono.fromCallable(
                        () -> {
                          String id =
                              call.getToolUseBlock() == null
                                  ? null
                                  : call.getToolUseBlock().getId();
                          if (StringUtils.isBlank(id)) {
                            throw new BusinessException(ErrorCode.INVALID_INPUT);
                          }
                          try (io.opentelemetry.context.Scope ignored =
                              AgentTracer.resolveDelegatedToolParent(ctx, id).makeCurrent()) {
                            List<DelegatedAssignment> input =
                                DelegatedAssignmentCodec.decode(call.getInput());
                            List<Map<String, String>> tasks =
                                start.apply(id, input).stream()
                                    .map(
                                        item ->
                                            Map.of(
                                                "id",
                                                item.id(),
                                                "goal",
                                                item.goal(),
                                                "status",
                                                item.status()))
                                    .toList();
                            return ToolResultBlock.text(
                                    JsonUtils.toJson(
                                        Map.of(
                                            "status",
                                            "accepted",
                                            "tasks",
                                            tasks,
                                            "message",
                                            "后台分工已受理，完成后会在本会话自动汇报。可立即回答当前进度，不要编造结果、等待或重复委派。")))
                                .withIdAndName(id, AgentToolNames.DELEGATE_TASKS);
                          }
                        }))
            .subscribeOn(scheduler);
      }
    };
  }
}
