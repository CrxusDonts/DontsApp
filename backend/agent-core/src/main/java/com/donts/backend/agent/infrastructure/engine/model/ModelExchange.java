package com.donts.backend.agent.infrastructure.engine.model;

import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelInvocation;
import com.donts.backend.agent.application.model.dto.ModelInvocation.*;
import com.donts.backend.agent.application.model.dto.ModelStreamEvent;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import io.agentscope.core.message.ContentBlock;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ThinkingBlock;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolResultState;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.GenerateOptions;
import io.agentscope.core.model.ToolSchema;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/** 端云共用的模型边界。只转换执行所需的内容，禁止透传 SDK 配置、元数据、工作区授权和工具实现。 */
public final class ModelExchange {
  /** Responses 的终态字段，主回合和子任务都会核对。 */
  private static final String STATUS = "openai.response.status";

  private ModelExchange() {}

  public static ModelInvocation request(
      String profileId,
      String version,
      ModelExecutionOptions policy,
      List<Msg> history,
      List<ToolSchema> tools,
      GenerateOptions options) {
    long timeout = policy.requestTimeoutSeconds() * 1000L;
    if (options != null
        && options.getExecutionConfig() != null
        && options.getExecutionConfig().getTimeout() != null) {
      timeout = Math.min(timeout, options.getExecutionConfig().getTimeout().toMillis());
    }
    int cap =
        options == null || options.getMaxTokens() == null
            ? policy.maxOutputTokens()
            : Math.min(policy.maxOutputTokens(), options.getMaxTokens());
    Limits limits =
        new Limits(
            cap,
            timeout,
            options == null ? policy.reasoningEffort() : options.getReasoningEffort(),
            options == null ? null : options.getParallelToolCalls());
    List<Message> messages =
        history.stream()
            .map(msg -> new Message(msg.getRole().name(), msg.getName(), encode(msg.getContent())))
            .toList();
    List<Tool> declarations =
        tools == null
            ? List.of()
            : tools.stream()
                .map(
                    tool ->
                        new Tool(
                            tool.getName(),
                            tool.getDescription(),
                            tool.getParameters(),
                            tool.getStrict()))
                .toList();
    return new ModelInvocation(profileId, version, limits, messages, declarations);
  }

  public static List<Msg> messages(ModelInvocation request) {
    return request.messages().stream()
        .map(
            message ->
                Msg.builder()
                    .role(MsgRole.valueOf(message.role()))
                    .name(message.name())
                    .content(decode(message.content()))
                    .build())
        .toList();
  }

  public static List<ToolSchema> tools(ModelInvocation request) {
    return request.tools().stream()
        .map(
            tool ->
                ToolSchema.builder()
                    .name(tool.name())
                    .description(tool.description())
                    .parameters(tool.parameters())
                    .strict(tool.strict())
                    .build())
        .toList();
  }

  public static ModelStreamEvent chunk(ChatResponse part) {
    Object status = part.getMetadata() == null ? null : part.getMetadata().get(STATUS);
    ModelStreamEvent.Chunk item =
        new ModelStreamEvent.Chunk(
            part.getId(),
            encode(part.getContent()),
            part.getFinishReason(),
            status instanceof String value ? value : null);
    return new ModelStreamEvent("chunk", item, null, null);
  }

  public static ChatResponse response(ModelStreamEvent.Chunk chunk, String apiStyle) {
    Map<String, Object> metadata = new HashMap<>();
    if ("gemini".equals(apiStyle)) {
      metadata.put(StructuredModelOutput.MODEL_API_STYLE, apiStyle);
    } else if (chunk.responseStatus() != null) {
      metadata.put(STATUS, chunk.responseStatus());
    }
    return new ChatResponse(
        chunk.id(), decode(chunk.content()), null, metadata, chunk.finishReason());
  }

  private static List<Block> encode(List<ContentBlock> content) {
    return content == null ? List.of() : content.stream().map(ModelExchange::encode).toList();
  }

  private static Block encode(ContentBlock block) {
    return switch (block) {
      case TextBlock text -> new Text(text.getText());
      case ThinkingBlock thought -> {
        Object encrypted =
            thought.getMetadata() == null
                ? null
                : thought.getMetadata().get(ModelStreamSupport.MD_REASONING_ENCRYPTED_CONTENT);
        yield new Thought(thought.getThinking(), encrypted instanceof String value ? value : null);
      }
      case ToolUseBlock call -> {
        Map<String, String> signature = GeminiToolSignature.identity(call);
        yield Call.builder()
            .id(call.getId())
            .name(call.getName())
            .input(call.getInput())
            .fragment(call.getContent())
            .signature(signature == null ? null : signature.get("geminiThoughtSignature"))
            .malformed(call.hasMalformedArguments() ? true : null)
            .build();
      }
      case ToolResultBlock result ->
          new Result(
              result.getId(),
              result.getName(),
              result.getOutput().stream().map(b -> ((TextBlock) b).getText()).toList(),
              result.getState() == null ? null : result.getState().name());
      default -> throw new BusinessException(ErrorCode.INVALID_INPUT);
    };
  }

  private static List<ContentBlock> decode(List<Block> blocks) {
    return blocks.stream().map(ModelExchange::decode).toList();
  }

  private static ContentBlock decode(Block block) {
    return switch (block) {
      case Text text -> TextBlock.builder().text(Objects.requireNonNull(text.text())).build();
      case Thought thought ->
          ThinkingBlock.builder()
              .thinking(thought.text())
              .metadata(
                  thought.encrypted() == null
                      ? Map.of()
                      : Map.of(
                          ModelStreamSupport.MD_REASONING_ENCRYPTED_CONTENT, thought.encrypted()))
              .build();
      case Call call -> {
        Map<String, Object> metadata = new HashMap<>();
        if (call.signature() != null) {
          metadata.put(ToolUseBlock.METADATA_THOUGHT_SIGNATURE, call.signature());
        }
        if (Boolean.TRUE.equals(call.malformed())) {
          metadata.put(ToolUseBlock.METADATA_MALFORMED_ARGUMENTS, true);
        }
        yield ToolUseBlock.builder()
            .id(call.id())
            .name(call.name())
            .input(call.input())
            .content(call.fragment())
            .metadata(metadata)
            .build();
      }
      case Result result -> {
        List<ContentBlock> output =
            result.output().stream()
                .<ContentBlock>map(s -> TextBlock.builder().text(Objects.requireNonNull(s)).build())
                .toList();
        ToolResultState state =
            result.state() == null
                ? ToolResultState.SUCCESS
                : ToolResultState.valueOf(result.state());
        yield new ToolResultBlock(result.id(), result.name(), output, Map.of(), state);
      }
    };
  }
}
