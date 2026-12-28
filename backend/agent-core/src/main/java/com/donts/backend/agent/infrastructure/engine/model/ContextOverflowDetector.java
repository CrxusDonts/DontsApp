package com.donts.backend.agent.infrastructure.engine.model;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import io.agentscope.core.model.ModelHttpException;
import io.agentscope.harness.agent.context.ContextBudgetExceededException;
import java.util.List;
import java.util.Locale;
import org.apache.commons.lang3.StringUtils;
import org.apache.commons.lang3.exception.ExceptionUtils;

/**
 * 双端模型上下文超窗识别器。
 *
 * <p>遍历完整 {@code getCause()} 链，统一识别 OpenAI Responses（HTTP 413、{@code context_length_exceeded}、
 * 400 上下文超限消息）与 Gemini（400 {@code INVALID_ARGUMENT} + token 超限消息）， 同时排除限流类（429 / TPM）等无关异常。
 */
public final class ContextOverflowDetector {
  /** 异常 cause 链最大遍历深度，防止自引用死循环。 */
  private static final int MAX_CAUSE_DEPTH = 16;

  /** OpenAI / 通用兼容接口 400 响应中指示上下文超限的关键词片段（全小写）。 */
  private static final List<String> OPENAI_OVERFLOW_PHRASES =
      List.of(
          "context_length_exceeded",
          "maximum context length",
          "context window",
          "exceeds the context",
          "context length",
          "too many tokens",
          "prompt is too long",
          "input is too long",
          "request too large",
          "token limit");

  /** Gemini 400 INVALID_ARGUMENT 响应中指示上下文超限的关键词片段（全小写）。 */
  private static final List<String> GEMINI_OVERFLOW_PHRASES =
      List.of(
          "token count",
          "maximum number of tokens",
          "exceeds the maximum",
          "input token",
          "context length",
          "too many tokens",
          "prompt is too long",
          "payload size exceeds");

  private ContextOverflowDetector() {}

  /**
   * 判断异常或其 cause 链是否代表模型上下文超窗错误。
   *
   * @param error 模型调用抛出的异常
   * @return 命中 OpenAI Responses、Gemini 或内部超窗异常时返回 {@code true}
   */
  public static boolean isContextOverflow(Throwable error) {
    List<Throwable> chain = ExceptionUtils.getThrowableList(error);
    int limit = Math.min(chain.size(), MAX_CAUSE_DEPTH);
    for (int depth = 0; depth < limit; depth++) {
      if (matchesSingle(chain.get(depth))) {
        return true;
      }
    }
    return false;
  }

  /** 宿主终态也识别压缩耗尽后的业务错误。该错误不能再次触发应急重试。 */
  public static boolean isScopeRequired(Throwable error) {
    return isContextOverflow(error)
        || ExceptionUtils.getThrowableList(error).stream()
            .limit(MAX_CAUSE_DEPTH)
            .anyMatch(
                cause ->
                    cause instanceof BusinessException business
                        && business.getCode() == ErrorCode.AGENT_SCOPE_REQUIRED);
  }

  private static boolean matchesSingle(Throwable cause) {
    if (cause instanceof ContextWindowOverflowException
        || cause instanceof ContextBudgetExceededException) {
      return true;
    }
    if (cause instanceof ModelHttpException http) {
      return isGenericHttpOverflow(http, cause.getMessage());
    }
    return false;
  }

  public static boolean matchesResponses(String message) {
    return matchesAnyPhrase(message, OPENAI_OVERFLOW_PHRASES);
  }

  public static boolean matchesGemini(String message) {
    return matchesAnyPhrase(message, GEMINI_OVERFLOW_PHRASES);
  }

  private static boolean isGenericHttpOverflow(ModelHttpException http, String message) {
    Integer status = http.getStatusCode();
    if (status == null) {
      return false;
    }
    if (status == 413) {
      return true;
    }
    return status == 400
        && (matchesAnyPhrase(message, OPENAI_OVERFLOW_PHRASES)
            || matchesAnyPhrase(message, GEMINI_OVERFLOW_PHRASES));
  }

  private static boolean matchesAnyPhrase(String raw, List<String> phrases) {
    if (StringUtils.isBlank(raw)) {
      return false;
    }
    String lower = raw.toLowerCase(Locale.ROOT);
    if (lower.contains("tokens per minute") || lower.contains("rate limit")) {
      return false;
    }
    for (String phrase : phrases) {
      if (lower.contains(phrase)) {
        return true;
      }
    }
    return false;
  }
}
