package com.donts.backend.agent.infrastructure.engine.delegation;

import com.donts.backend.agent.application.conversation.dto.OpenReferenceResult;
import com.donts.backend.agent.application.execution.dto.ToolCall;
import com.donts.backend.agent.application.execution.dto.ToolOutcome;
import com.donts.backend.agent.application.execution.tool.ToolHandler;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.contentedit.DocumentAuthoringTools;
import com.donts.backend.agent.infrastructure.engine.context.OutputInputMessages;
import com.donts.backend.agent.infrastructure.engine.delegation.ActiveDelegatedRunRegistry.ActiveRunHandle;
import com.donts.backend.agent.infrastructure.engine.research.UnifiedReadRefTool;
import com.donts.backend.agent.infrastructure.engine.research.UnifiedSearchTool;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolResultState;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.ToolBase;
import io.agentscope.core.tool.ToolCallParam;
import io.agentscope.core.tool.Toolkit;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.UUID;
import java.util.function.BooleanSupplier;
import lombok.RequiredArgsConstructor;
import reactor.core.publisher.Mono;
import reactor.core.scheduler.Scheduler;

/** 将当前云端账号下的知识检索及引用读取适配为原生子任务工具。 */
@RequiredArgsConstructor
final class CloudDelegatedReadTools implements DelegatedTaskEngine.ReadTools {
  /**
   * 统一只读检索工具（search）。
   */
  private final UnifiedSearchTool unifiedSearch;

  /**
   * 只读文档读取工具来源（仅取 read_doc，绝不暴露写入）。
   */
  private final DocumentAuthoringTools documentAuthoring;

  /**
   * 统一只读引用分页读取工具（read_ref）。
   */
  private final UnifiedReadRefTool unifiedReadRef;

  /** 隔离云端检索与引用存储的阻塞操作。 */
  private final Scheduler agentBlockingScheduler;

  @Override
  public Map<String, AgentTool> buildReadOnlyCandidates(
      DelegatedInvocation invocation, String childId, ActiveRunHandle handle) {
    Map<String, AgentTool> candidates = new LinkedHashMap<>();
    RunLease lease = invocation.lease();
    if (unifiedSearch != null) {
      AgentTool searchTool = wrapReadOnlyHandler(invocation, childId, handle, unifiedSearch);
      candidates.put(unifiedSearch.name(), searchTool);
    }
    if (documentAuthoring != null) {
      BooleanSupplier childActive =
          () -> !handle.isCancelled() && invocation.control().keepRunning();
      BooleanSupplier vision =
          invocation.visionSupported() == null ? () -> false : invocation.visionSupported();
      Toolkit docToolkit = documentAuthoring.readOnlyToolkit(lease, childActive, vision);
      putIfPresent(candidates, docToolkit, AgentToolNames.READ_DOC);
    }
    if (unifiedReadRef != null) {
      AgentTool readRefTool = wrapReadOnlyHandler(invocation, childId, handle, unifiedReadRef);
      candidates.put(unifiedReadRef.name(), readRefTool);
    }
    return candidates;
  }

  private static void putIfPresent(Map<String, AgentTool> target, Toolkit source, String toolName) {
    AgentTool tool = source.getTool(toolName);
    if (tool != null) {
      target.put(toolName, tool);
    }
  }

  private <I, O> AgentTool wrapReadOnlyHandler(
      DelegatedInvocation invocation,
      String childId,
      ActiveRunHandle handle,
      ToolHandler<I, O> handler) {
    Map<String, Object> jsonSchema = handler.inputSchema(true).jsonSchema();
    ToolBase.Builder definition =
        ToolBase.builder()
            .name(handler.name())
            .description(handler.description())
            .readOnly(true)
            .concurrencySafe(handler.concurrencySafe())
            .inputSchema(jsonSchema);
    return new ToolBase(definition) {
      @Override
      public Mono<ToolResultBlock> callAsync(ToolCallParam param) {
        return Mono.fromCallable(
                () -> invokeReadOnlyHandler(invocation, childId, handle, handler, param))
            .subscribeOn(agentBlockingScheduler);
      }
    };
  }

  private <I, O> ToolResultBlock invokeReadOnlyHandler(
      DelegatedInvocation invocation,
      String childId,
      ActiveRunHandle handle,
      ToolHandler<I, O> handler,
      ToolCallParam param) {
    ToolUseBlock useBlock = param.getToolUseBlock();
    String rawCallId = useBlock == null ? UUID.randomUUID().toString() : useBlock.getId();
    Map<String, Object> safeArgs = Objects.requireNonNullElse(param.getInput(), Map.of());
    I decoded;
    try {
      decoded = handler.inputSchema(true).decode(safeArgs);
    } catch (BusinessException | IllegalArgumentException invalid) {
      return ToolResultBlock.error("invalid_tool_arguments")
          .withIdAndName(rawCallId, handler.name());
    }
    String inputHash = DigestUtils.sha256Hex(JsonUtils.toCanonicalJson(safeArgs));
    ToolCall call =
        ToolCall.builder()
            .lease(invocation.lease())
            .callId(childId + ":" + rawCallId)
            .toolName(handler.name())
            .inputHash(inputHash)
            .sandboxFiles(null)
            .deadline(invocation.control().deadline())
            .active(() -> !handle.isCancelled() && invocation.control().keepRunning())
            .build();
    ToolOutcome<O> outcome = handler.invoke(decoded, call);
    return toToolResult(rawCallId, handler.name(), outcome);
  }

  private static ToolResultBlock toToolResult(
      String callId, String toolName, ToolOutcome<?> outcome) {
    if (outcome instanceof ToolOutcome.Succeeded<?> ok) {
      Map<String, Object> body = new LinkedHashMap<>();
      body.put("status", "ok");
      if (ok.summary() != null) {
        body.put("summary", ok.summary());
      }
      body.put("data", ok.value());
      if (!ok.metadata().isEmpty()) {
        body.put("metadata", ok.metadata());
      }
      String json = JsonUtils.toJson(body);
      if (ok.value() instanceof OpenReferenceResult ref && ref.image() != null) {
        TextBlock description = TextBlock.builder().text(json).build();
        return ToolResultBlock.of(List.of(description, OutputInputMessages.imageBlock(ref.image())))
            .withIdAndName(callId, toolName);
      }
      return ToolResultBlock.text(json).withIdAndName(callId, toolName);
    }
    if (outcome instanceof ToolOutcome.Failed<?> failed) {
      Map<String, Object> body = new LinkedHashMap<>();
      body.put("status", "error");
      body.put("category", failed.category().getCode());
      body.put("code", failed.code());
      body.put("diagnostic", failed.diagnostic());
      body.put("retryable", failed.retryable());
      if (failed.suggestedAction() != null) {
        body.put("suggestedAction", failed.suggestedAction());
      }
      return ToolResultBlock.text(JsonUtils.toJson(body))
          .withState(ToolResultState.ERROR)
          .withIdAndName(callId, toolName);
    }
    return ToolResultBlock.error("unsupported_delegated_outcome").withIdAndName(callId, toolName);
  }
}
