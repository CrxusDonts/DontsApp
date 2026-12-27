package com.donts.backend.agent.infrastructure.engine.model.provider;

import com.donts.backend.agent.infrastructure.engine.model.ContextOverflowDetector;
import com.donts.backend.agent.infrastructure.engine.model.ContextWindowOverflowException;
import com.google.genai.errors.ApiException;
import com.google.genai.errors.GenAiIOException;
import com.openai.errors.OpenAIIoException;
import com.openai.errors.OpenAIServiceException;
import io.agentscope.core.model.ModelHttpException;
import java.io.IOException;
import java.util.concurrent.CancellationException;
import org.apache.commons.lang3.StringUtils;
import org.apache.commons.lang3.exception.ExceptionUtils;

/** 将 SDK 异常归一到 AgentScope HTTP 状态或可恢复的上下文错误。原始供应商报文不能离开适配器。 */
public final class ProviderFailures {
  private ProviderFailures() {}

  public static Throwable normalize(Throwable failure) {
    boolean interrupted = false;
    for (Throwable cause : ExceptionUtils.getThrowableList(failure)) {
      if (cause instanceof InterruptedException || cause instanceof CancellationException) {
        return failure;
      }
      if (cause instanceof OpenAIServiceException service) {
        int status = service.statusCode();
        boolean overflow =
            status == 413
                || service.code().filter("context_length_exceeded"::equalsIgnoreCase).isPresent()
                || (status == 400
                    && (ContextOverflowDetector.matchesResponses(service.getMessage())
                        || ContextOverflowDetector.matchesResponses(
                            String.valueOf(service.body()))));
        return http(status, overflow);
      }
      if (cause instanceof ApiException google) {
        int status = google.code();
        boolean overflow =
            status == 413
                || (status == 400
                    && (StringUtils.isBlank(google.status())
                        || "INVALID_ARGUMENT".equalsIgnoreCase(google.status().strip()))
                    && (ContextOverflowDetector.matchesGemini(google.message())
                        || ContextOverflowDetector.matchesGemini(google.getMessage())));
        return http(status, overflow);
      }
      interrupted |= cause instanceof GenAiIOException || cause instanceof OpenAIIoException;
    }
    if (interrupted && !(failure instanceof IOException)) {
      return new IOException("Model transport interrupted", failure);
    }
    return failure;
  }

  private static Throwable http(int status, boolean overflow) {
    HttpFailure failure = new HttpFailure(status);
    return overflow ? new ContextWindowOverflowException("provider_overflow", failure) : failure;
  }

  private static final class HttpFailure extends RuntimeException implements ModelHttpException {
    /** 提供给重试、诊断与回执的脱敏状态码。 */
    private final int status;

    HttpFailure(int status) {
      super("Model HTTP " + status);
      this.status = status;
    }

    @Override
    public Integer getStatusCode() {
      return status;
    }
  }
}
