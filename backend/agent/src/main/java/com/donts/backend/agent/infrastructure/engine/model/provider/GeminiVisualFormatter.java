package com.donts.backend.agent.infrastructure.engine.model.provider;

import com.google.genai.types.Content;
import com.google.genai.types.GenerateContentConfig;
import com.google.genai.types.GenerateContentResponse;
import com.google.genai.types.Part;
import io.agentscope.core.message.ContentBlock;
import io.agentscope.core.message.ImageBlock;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.GenerateOptions;
import io.agentscope.extensions.model.gemini.formatter.GeminiChatFormatter;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.apache.commons.lang3.StringUtils;

/** Gemini 工具结果保留结构化回执，图片作为同轮的原生图片输入发送。 */
@RequiredArgsConstructor
final class GeminiVisualFormatter extends GeminiChatFormatter {
  /** 仅供本适配器从本轮 GenerateOptions 取回系统规则，不写回消息历史。 */
  private static final String INSTRUCTION = "dontsapp.gemini.system";

  /** 可选的单次请求观测，配置探测不绑定任务。 */
  private final ProviderRequestObservation observation;

  /**
   * 将纯文本规则放入 Gemini 原生 systemInstruction，
   * 否则工具回执后的语言提示会被模型误当成用户追加的任务。
   */
  static Request prepare(List<Msg> history, GenerateOptions options) {
    List<Msg> messages = new ArrayList<>();
    List<String> instructions = new ArrayList<>();
    for (Msg message : history) {
      if (message.getRole() == MsgRole.SYSTEM
          && message.getContent().stream().allMatch(TextBlock.class::isInstance)
          && StringUtils.isNotBlank(message.getTextContent())) {
        instructions.add(message.getTextContent());
      } else {
        messages.add(message);
      }
    }
    if (instructions.isEmpty() || messages.isEmpty()) {
      return new Request(history, options);
    }
    GenerateOptions system =
        GenerateOptions.builder()
            .additionalBodyParam(INSTRUCTION, String.join("\n\n", instructions))
            .build();
    return new Request(List.copyOf(messages), GenerateOptions.mergeOptions(system, options));
  }

  /**
   * @param messages 用户目标、历史与完整工具对
   * @param options 含当前请求专属系统指令的选项
   */
  record Request(List<Msg> messages, GenerateOptions options) {}

  @Override
  public void applyOptions(
      GenerateContentConfig.Builder configBuilder,
      GenerateOptions options,
      GenerateOptions defaultOptions) {
    super.applyOptions(configBuilder, options, defaultOptions);
    if (options != null
        && options.getAdditionalBodyParams() != null
        && options.getAdditionalBodyParams().get(INSTRUCTION) instanceof String instructions) {
      configBuilder.systemInstruction(Content.fromParts(Part.fromText(instructions)));
    }
  }

  @Override
  public ChatResponse parseResponse(GenerateContentResponse response, Instant startTime) {
    String finish =
        response
            .candidates()
            .filter(candidates -> !candidates.isEmpty())
            .flatMap(candidates -> candidates.getFirst().finishReason())
            .map(Object::toString)
            .orElseGet(() -> promptBlockReason(response));
    if (observation != null) {
      observation.acceptGemini(response, finish);
    }
    ChatResponse parsed = super.parseResponse(response, startTime);
    return parsed.getFinishReason() != null || finish == null
        ? parsed
        : new ChatResponse(
            parsed.getId(), parsed.getContent(), parsed.getUsage(), parsed.getMetadata(), finish);
  }

  private static String promptBlockReason(GenerateContentResponse response) {
    return response
        .promptFeedback()
        .flatMap(feedback -> feedback.blockReason())
        .map(Object::toString)
        .filter(
            reason ->
                !"BLOCKED_REASON_UNSPECIFIED".equals(reason)
                    && !"BLOCK_REASON_UNSPECIFIED".equals(reason))
        .orElse(null);
  }

  @Override
  protected List<Content> doFormat(List<Msg> messages) {
    List<Msg> projected = new ArrayList<>(messages.size());
    List<ContentBlock> visuals = new ArrayList<>();
    for (Msg message : messages) {
      if (message.getContent().stream().noneMatch(ToolResultBlock.class::isInstance)) {
        appendVisuals(projected, visuals);
        projected.add(message);
        continue;
      }
      List<ContentBlock> content = new ArrayList<>(message.getContent().size());
      for (ContentBlock block : message.getContent()) {
        if (block instanceof ToolResultBlock result) {
          content.add(projectToolResult(result, visuals));
        } else {
          content.add(block);
        }
      }
      projected.add(message.withContent(content));
    }
    appendVisuals(projected, visuals);
    return super.doFormat(projected);
  }

  private static ToolResultBlock projectToolResult(
      ToolResultBlock result, List<ContentBlock> visuals) {
    List<ImageBlock> images =
        result.getOutput().stream()
            .filter(ImageBlock.class::isInstance)
            .map(ImageBlock.class::cast)
            .toList();
    if (images.isEmpty()) {
      return result;
    }
    TextBlock label = TextBlock.builder().text("工具 " + result.getName() + " 返回的图片（资料）").build();
    visuals.add(label);
    visuals.addAll(images);
    List<ContentBlock> remaining =
        result.getOutput().stream().filter(block -> !(block instanceof ImageBlock)).toList();
    return new ToolResultBlock(
        result.getId(), result.getName(), remaining, result.getMetadata(), result.getState());
  }

  private static void appendVisuals(List<Msg> projected, List<ContentBlock> visuals) {
    if (!visuals.isEmpty()) {
      // 并行工具的回执全部排在图片前，保持调用和回执的顺序。
      Msg images = Msg.builder().role(MsgRole.USER).content(List.copyOf(visuals)).build();
      projected.add(images);
      visuals.clear();
    }
  }
}
