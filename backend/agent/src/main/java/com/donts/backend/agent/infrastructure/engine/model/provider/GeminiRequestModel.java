package com.donts.backend.agent.infrastructure.engine.model.provider;

import com.donts.backend.agent.application.model.ModelReasoningEffortPolicy;
import com.donts.backend.agent.application.model.ModelReasoningEffortPolicy.GeminiThinkingMode;
import com.donts.backend.agent.application.model.dto.ModelConfiguration;
import com.donts.backend.agent.infrastructure.engine.model.TaskModelRequestAssembler;
import com.google.genai.types.ClientOptions;
import com.google.genai.types.HttpOptions;
import io.agentscope.core.message.Msg;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.GenerateOptions;
import io.agentscope.core.model.ToolSchema;
import io.agentscope.extensions.model.gemini.GeminiChatModel;
import java.util.List;
import org.apache.commons.lang3.StringUtils;
import reactor.core.publisher.Flux;

/** 在框架合并默认值前选定一种思考模式。SDK 负责最终的 Gemini 请求、流和重试。 */
final class GeminiRequestModel extends GeminiChatModel {
  /** 模型可用的协议字段。 */
  private final GeminiThinkingMode mode;

  /** 由账号与模型版本绑定的默认强度。 */
  private final String effort;

  /** 只在支持思考且预算不为零时请求可见摘要。 */
  private final boolean summary;

  GeminiRequestModel(
      ModelConfiguration config,
      String apiKey,
      HttpOptions http,
      ClientOptions client,
      GenerateOptions defaults,
      GeminiVisualFormatter formatter,
      String effort) {
    super(
        apiKey,
        config.baseUrl(),
        config.modelName(),
        true,
        null,
        null,
        false,
        http,
        null,
        client,
        defaults,
        formatter);
    mode = ModelReasoningEffortPolicy.geminiThinkingMode(config.modelName());
    this.effort = effort;
    summary = config.reasoningSummary();
  }

  @Override
  protected Flux<ChatResponse> doStream(
      List<Msg> messages, List<ToolSchema> tools, GenerateOptions input) {
    GenerateOptions selected = thinking(input, mode, effort, summary);
    return super.doStream(messages, tools, selected);
  }

  static GenerateOptions thinking(
      GenerateOptions input, GeminiThinkingMode mode, String fallback, boolean summary) {
    String raw = input == null ? null : input.getReasoningEffort();
    String effort = StringUtils.defaultIfBlank(raw, fallback);
    Integer budget = input == null ? null : input.getThinkingBudget();
    if (budget == null && mode == GeminiThinkingMode.THINKING_BUDGET && effort != null) {
      budget = ModelReasoningEffortPolicy.geminiThinkingBudget(effort);
    }
    String level =
        budget == null
                && mode == GeminiThinkingMode.THINKING_LEVEL
                && !ModelReasoningEffortPolicy.EFFORT_NONE.equals(effort)
            ? effort
            : null;
    boolean include =
        summary && mode != GeminiThinkingMode.UNSUPPORTED && !Integer.valueOf(0).equals(budget);
    GenerateOptions.Builder request =
        GenerateOptions.builder()
            .thinkingBudget(budget)
            .reasoningEffort(level)
            .includeThoughts(include ? Boolean.TRUE : null);
    if (input != null) {
      TaskModelRequestAssembler.generation(request, input)
          .maxTokens(input.getMaxTokens())
          .executionConfig(input.getExecutionConfig())
          .additionalBodyParams(input.getAdditionalBodyParams());
    }
    return request.build();
  }
}
