package com.donts.backend.agent.infrastructure.engine.model.provider;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.infrastructure.engine.model.ContextOverflowDetector;
import com.google.genai.errors.ApiException;
import com.openai.errors.OpenAIServiceException;
import java.util.Optional;
import org.junit.jupiter.api.Test;

class ProviderFailuresTest {
  private static boolean overflow(Throwable error) {
    return ContextOverflowDetector.isContextOverflow(ProviderFailures.normalize(error));
  }

  @Test
  void detectsOpenAiAndGeminiContextOverflowAcrossCauseChainsWithoutMisclassifyingRateLimits() {
    OpenAIServiceException openAi413 = mock(OpenAIServiceException.class);
    when(openAi413.statusCode()).thenReturn(413);
    when(openAi413.code()).thenReturn(Optional.empty());
    assertThat(overflow(new RuntimeException("wrap", openAi413))).isTrue();

    OpenAIServiceException openAiCode = mock(OpenAIServiceException.class);
    when(openAiCode.statusCode()).thenReturn(400);
    when(openAiCode.code()).thenReturn(Optional.of("context_length_exceeded"));
    assertThat(overflow(openAiCode)).isTrue();

    OpenAIServiceException openAi400Message = mock(OpenAIServiceException.class);
    when(openAi400Message.statusCode()).thenReturn(400);
    when(openAi400Message.code()).thenReturn(Optional.empty());
    when(openAi400Message.getMessage())
        .thenReturn("Your input exceeds the context window of this model.");
    assertThat(overflow(openAi400Message)).isTrue();

    OpenAIServiceException openAi429 = mock(OpenAIServiceException.class);
    when(openAi429.statusCode()).thenReturn(429);
    when(openAi429.code()).thenReturn(Optional.of("rate_limit_exceeded"));
    when(openAi429.getMessage()).thenReturn("Rate limit reached for tokens per minute");
    assertThat(overflow(openAi429)).isFalse();

    ApiException geminiOverflow =
        new ApiException(
            400,
            "INVALID_ARGUMENT",
            "The input token count (1050000) exceeds the maximum number of tokens allowed (1048576).");
    assertThat(overflow(new IllegalStateException(geminiOverflow))).isTrue();

    ApiException geminiOther400 =
        new ApiException(400, "INVALID_ARGUMENT", "Invalid JSON schema in function declaration");
    assertThat(overflow(geminiOther400)).isFalse();

    ApiException gemini429 =
        new ApiException(429, "RESOURCE_EXHAUSTED", "Quota exceeded for token count per minute");
    assertThat(overflow(gemini429)).isFalse();
  }
}
