package com.donts.backend.agent.application.task;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining;
import com.donts.backend.agent.application.task.port.TaskBudgetStore.ModelCall;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.time.Duration;
import org.junit.jupiter.api.Test;

class ModelBudgetTest {
  private static final long MIN = ModelExecutionOptions.MIN_ACTIVE_MILLIS;

  @Test
  void mainAnswerGetsOneFullRequestAtTheExactOutputBoundary() {
    var remaining = new ExecutionBudgetRemaining(MIN, 2);
    ModelCall.DERIVED.require(remaining, 8192, 16384);
    assertThatThrownBy(() -> ModelCall.DERIVED.require(remaining, 8192, 16383))
        .isInstanceOf(ParentRequestReservedException.class);
    assertThatThrownBy(
            () -> ModelCall.DERIVED.require(remaining, Integer.MAX_VALUE, Integer.MAX_VALUE))
        .isInstanceOf(ParentRequestReservedException.class);
    var last = new ExecutionBudgetRemaining(MIN, 1);
    assertThatThrownBy(() -> ModelCall.DERIVED.require(last, 8192, Long.MAX_VALUE))
        .isInstanceOf(ParentRequestReservedException.class);
    ModelCall.MAIN.require(last, 8192, 8192);
    assertThat(ModelCall.DERIVED.requestLimit(1)).isZero();
    assertThat(ModelCall.MAIN.requestLimit(1)).isOne();
  }

  @Test
  void retrySubtractsTheFailedRequestAndTheBackoffBeforeCheckingHeadroom() {
    var two = new ExecutionBudgetRemaining(MIN + 1000, 2);
    assertThat(ModelCall.MAIN.canRetry(two, Duration.ofSeconds(1))).isTrue();
    assertThat(ModelCall.DERIVED.canRetry(two, Duration.ZERO)).isFalse();
    var three = new ExecutionBudgetRemaining(MIN + 1000, 3);
    assertThat(ModelCall.DERIVED.canRetry(three, Duration.ofSeconds(1))).isTrue();
    assertThat(ModelCall.DERIVED.canRetry(three, Duration.ofMillis(1001))).isFalse();
  }

  @Test
  void aTaskThatCannotRunItsMainModelIsActuallyExhausted() {
    for (var call : ModelCall.values()) {
      assertThatThrownBy(() -> call.require(new ExecutionBudgetRemaining(MIN - 1, 3), 16, 32))
          .isInstanceOfSatisfying(
              BusinessException.class,
              failure -> assertThat(failure.getCode()).isEqualTo(ErrorCode.AGENT_BUDGET_EXHAUSTED));
      assertThatThrownBy(() -> call.require(new ExecutionBudgetRemaining(MIN, 0), 16, 32))
          .isInstanceOf(BusinessException.class);
      assertThatThrownBy(() -> call.require(new ExecutionBudgetRemaining(MIN, 3), 16, 15))
          .isInstanceOf(BusinessException.class);
    }
  }
}
