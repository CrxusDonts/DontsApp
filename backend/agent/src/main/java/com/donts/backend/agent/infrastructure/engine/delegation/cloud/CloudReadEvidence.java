package com.donts.backend.agent.infrastructure.engine.delegation.cloud;

import com.donts.backend.agent.application.execution.ToolTracePreview;
import com.donts.backend.agent.application.execution.TraceText;
import com.donts.backend.agent.application.task.dto.DelegatedTaskStepView;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.DelegatedTaskStore;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.domain.task.model.DelegatedStepKind;
import com.donts.backend.agent.domain.task.model.DelegatedStepStatus;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.common.validation.UuidValidator;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolResultState;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.ToolBase;
import io.agentscope.core.tool.ToolCallParam;
import java.time.Duration;
import java.util.Map;
import java.util.Objects;
import java.util.UUID;
import lombok.RequiredArgsConstructor;
import org.apache.commons.lang3.StringUtils;
import org.springframework.stereotype.Component;
import reactor.core.publisher.Mono;
import reactor.core.scheduler.Scheduler;

/** 所有后台只读工具共用原任务额度和脱敏轨迹。工具调用标识按子任务隔离。 */
@Component
@RequiredArgsConstructor
final class CloudReadEvidence {
  /** 子任务工具输入快照上限。 */
  private static final int MAX_STEP_INPUT_CHARS = 4096;

  /** 子任务工具输出预览上限。 */
  private static final int MAX_STEP_OUTPUT_CHARS = 1200;

  /** 任务只读工具预算。 */
  private final TaskBudgetStore budgets;

  /** 真实调用步骤和材料引用的持久化。 */
  private final DelegatedTaskStore tasks;

  /** 隔离数据库和工具阻塞操作。 */
  private final Scheduler agentBlockingScheduler;

  AgentTool meter(RunLease lease, AgentTool source) {
    ToolBase.Builder definition =
        ToolBase.builder()
            .name(source.getName())
            .description(source.getDescription())
            .readOnly(true)
            .inputSchema(source.getParameters());
    return new ToolBase(definition) {
      @Override
      public Mono<ToolResultBlock> callAsync(ToolCallParam param) {
        return Mono.defer(() -> invoke(lease, source, param)).subscribeOn(agentBlockingScheduler);
      }
    };
  }

  private Mono<ToolResultBlock> invoke(RunLease lease, AgentTool source, ToolCallParam param) {
    String name = source.getName();
    Map<String, Object> input = Objects.requireNonNullElse(param.getInput(), Map.of());
    String callId =
        param.getToolUseBlock() == null
            ? UUID.randomUUID().toString()
            : param.getToolUseBlock().getId();
    String hash = DigestUtils.sha256Hex(JsonUtils.toCanonicalJson(input));
    String childId = lease.childId();
    String title = resolveToolTitle(name);
    Object cleaned = TraceText.clean(input);
    String inputJson =
        TraceText.limit(TraceText.scrub(JsonUtils.toJson(cleaned)), MAX_STEP_INPUT_CHARS);
    String preview = ToolTracePreview.inputPreview(name, cleaned);
    String activity = preview.isEmpty() ? title : TraceText.limit(title + "：" + preview, 200);
    DelegatedTaskStepView step =
        tasks.recordStepStart(
            lease,
            childId,
            DelegatedStepKind.TOOL_CALL.getCode(),
            title,
            preview,
            inputJson,
            activity);
    if (step == null) {
      return Mono.error(new java.util.concurrent.CancellationException("Inactive reader"));
    }
    long start = System.nanoTime();
    return Mono.defer(
            () -> {
              budgets.reserveTool(lease, name, childId + ":" + callId, hash, false, false);
              return source.callAsync(param);
            })
        .publishOn(agentBlockingScheduler)
        .doOnSuccess(
            block -> {
              String output = extractTextOutput(block);
              boolean failed = block == null || block.getState() == ToolResultState.ERROR;
              finish(
                  lease,
                  step,
                  start,
                  failed,
                  buildOutputPreview(output, failed),
                  failed ? null : extractMaterialId(name, output));
            })
        .doOnError(
            error -> finish(lease, step, start, true, error.getClass().getSimpleName(), null));
  }

  private void finish(
      RunLease lease,
      DelegatedTaskStepView step,
      long start,
      boolean failed,
      String preview,
      String material) {
    DelegatedStepStatus status =
        failed ? DelegatedStepStatus.FAILED : DelegatedStepStatus.COMPLETED;
    long millis = Duration.ofNanos(System.nanoTime() - start).toMillis();
    tasks.finishStep(
        lease,
        lease.childId(),
        step.id(),
        status.getCode(),
        null,
        preview,
        material,
        millis,
        "正在整理工具结果");
  }

  /**
   * 从 {@code read_ref}/{@code read_doc} 的 JSON 输出中提取关联材料 UUID，无效或非目标工具返回 {@code null}。
   *
   * @param toolName 工具名称
   * @param rawOutput 原始工具文本输出
   * @return 标准 36 位材料 UUID 或空
   */
  static String extractMaterialId(String toolName, String rawOutput) {
    if (StringUtils.isBlank(rawOutput)) {
      return null;
    }
    if (!AgentToolNames.READ_REF.equals(toolName) && !AgentToolNames.READ_DOC.equals(toolName)) {
      return null;
    }
    try {
      Object parsed = JsonUtils.fromJson(rawOutput, Object.class);
      if (!(parsed instanceof Map<?, ?> map)) {
        return null;
      }
      Object candidate = null;
      if (map.get("material") instanceof Map<?, ?> material) {
        candidate = material.get("id");
      } else if (map.get("data") instanceof Map<?, ?> data
          && data.get("ref") instanceof Map<?, ?> ref) {
        candidate = ref.get("materialId");
      } else if (map.get("ref") instanceof Map<?, ?> ref) {
        candidate = ref.get("materialId");
      }
      if (candidate instanceof String id && UuidValidator.isCanonical(id)) {
        return id;
      }
    } catch (RuntimeException ignored) {
      return null;
    }
    return null;
  }

  private static String resolveToolTitle(String toolName) {
    return com.donts.backend.agent.infrastructure.engine.AgentTool.find(toolName)
        .map(com.donts.backend.agent.infrastructure.engine.AgentTool::getDesc)
        .orElse(toolName);
  }

  private static String extractTextOutput(ToolResultBlock block) {
    if (block == null || block.getOutput() == null || block.getOutput().isEmpty()) {
      return "";
    }
    return block.getOutput().stream()
        .filter(TextBlock.class::isInstance)
        .map(TextBlock.class::cast)
        .map(TextBlock::getText)
        .filter(StringUtils::isNotBlank)
        .findFirst()
        .orElse("");
  }

  private static String buildOutputPreview(String rawOutput, boolean isError) {
    if (StringUtils.isBlank(rawOutput)) {
      return null;
    }
    String preview = ToolTracePreview.outputPreview(rawOutput);
    if (!preview.isEmpty()) {
      return preview;
    }
    String scrubbed = isError ? TraceText.scrub(rawOutput) : TraceText.output(rawOutput);
    String limited = TraceText.limit(scrubbed.strip(), MAX_STEP_OUTPUT_CHARS);
    return limited.isEmpty() ? null : limited;
  }
}
