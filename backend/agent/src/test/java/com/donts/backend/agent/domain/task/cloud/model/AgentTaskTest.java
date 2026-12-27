package com.donts.backend.agent.domain.task.cloud.model;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.donts.backend.agent.domain.task.model.DeliveryVerdict;
import com.donts.backend.agent.domain.task.model.TaskBlockerCode;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.util.List;
import org.junit.jupiter.api.Test;

class AgentTaskTest {
  private static final String TASK_ID = "00000000-0000-0000-0000-000000000101";
  private static final String CONVERSATION_ID = "00000000-0000-0000-0000-000000000102";
  private static final String OWNER_ID = "owner-1";
  private static final String TRIGGER_MSG_ID = "00000000-0000-0000-0000-000000000103";

  @Test
  void prepareReplaceAllowsTerminalStatesWithoutChangingStatus() {
    for (TaskStatus status :
        List.of(TaskStatus.COMPLETED, TaskStatus.BLOCKED, TaskStatus.CANCELLED)) {
      AgentTask task = replaceableTask(status).toBuilder().fence(3L).answer("旧答案").build();

      TaskTransition transition = task.prepareReplace(1L);

      assertThat(transition.next()).isSameAs(task);
      assertThat(transition.invalidatePendingProposals()).isFalse();
      assertThat(transition.openNewBudgetEpoch()).isFalse();
      assertThat(transition.closeActiveStream()).isFalse();
      assertThat(transition.requeue()).isFalse();
      assertThat(transition.eventIntent()).isEqualTo(TaskEventIntent.NONE);
    }
  }

  @Test
  void prepareReplaceCancelsWaitingConfirmationIncrementsFenceAndInvalidatesProposals() {
    AgentTask waiting =
        replaceableTask(TaskStatus.WAITING_CONFIRMATION).toBuilder()
            .fence(4L)
            .answer("旧草稿")
            .blocker(TaskBlockerCode.APPROVAL_REQUIRED.getCode())
            .hasPendingProposals(true)
            .build();

    TaskTransition transition = waiting.prepareReplace(1L);
    AgentTask next = transition.next();

    assertThat(next.status()).isEqualTo(TaskStatus.CANCELLED);
    assertThat(next.fence()).isEqualTo(5L);
    assertThat(next.answer()).isNull();
    assertThat(next.blocker()).isNull();
    assertThat(next.currentRunId()).isNull();
    assertThat(next.hasPendingProposals()).isFalse();
    assertThat(transition.invalidatePendingProposals()).isTrue();
    assertThat(transition.openNewBudgetEpoch()).isFalse();
    assertThat(transition.closeActiveStream()).isTrue();
    assertThat(transition.requeue()).isFalse();
    assertThat(transition.eventIntent()).isEqualTo(TaskEventIntent.TASK);
  }

  @Test
  void unconfirmedWriteBlocksReplayEvenAfterStoppingWithoutAProposalOrDelivery() {
    String unknown = TaskBlockerCode.EXTERNAL_OUTCOME_UNKNOWN.getCode();
    AgentTask running = replaceableTask(TaskStatus.RUNNING);
    AgentTask blocked = running.finish("run", 1L, 1L, null, unknown).next();
    assertConflict(() -> blocked.resume(1L, "session"));
    assertConflict(() -> blocked.prepareReplace(1L));

    AgentTask stopping = running.cancel().next();
    DeliveryAssessment unresolved =
        new DeliveryAssessment(DeliveryVerdict.BLOCKED, List.of(), null, null, unknown);
    for (AgentTask cancelled :
        List.of(
            blocked.cancel().next(),
            stopping.finish("run", 1L, 1L, null, unknown).next(),
            stopping
                .finish("run", 1L, 1L, unresolved, TaskBlockerCode.EXECUTION_STOPPED.getCode())
                .next())) {
      assertThat(cancelled.status()).isEqualTo(TaskStatus.CANCELLED);
      assertThat(cancelled.blocker()).isEqualTo(unknown);
      assertConflict(() -> cancelled.cancel().next().prepareReplace(1L));
    }

    // 已经派发的提案由宿主核实，收到确定回执后不应残留人为生成的未知标记。
    AgentTask executing =
        replaceableTask(TaskStatus.WAITING_CONFIRMATION).toBuilder()
            .hasInFlightExternalAction(true)
            .build();
    AgentTask stopped = executing.cancel().next();
    assertConflict(() -> stopped.prepareReplace(1L));
    AgentTask verified = stopped.toBuilder().hasInFlightExternalAction(false).build();
    assertThat(verified.prepareReplace(1L).next()).isSameAs(verified);
  }

  @Test
  void prepareReplaceRejectsDisallowedStatusesAndPreconditions() {
    for (TaskStatus status : List.of(TaskStatus.QUEUED, TaskStatus.RUNNING, TaskStatus.STOPPING)) {
      AgentTask task = replaceableTask(status);
      assertConflict(() -> task.prepareReplace(1L));
    }

    AgentTask completed = replaceableTask(TaskStatus.COMPLETED);
    assertConflict(() -> completed.prepareReplace(2L));
    assertConflict(() -> completed.toBuilder().workflowBacked(true).build().prepareReplace(1L));
    assertConflict(
        () -> completed.toBuilder().hasInFlightExternalAction(true).build().prepareReplace(1L));
    assertConflict(() -> completed.toBuilder().hasUnknownDelivery(true).build().prepareReplace(1L));
    assertConflict(
        () -> completed.toBuilder().supersededByTaskId("task-new").build().prepareReplace(1L));
    assertConflict(() -> completed.toBuilder().triggerMessageId(null).build().prepareReplace(1L));
    assertConflict(() -> completed.toBuilder().triggerMessageId("   ").build().prepareReplace(1L));
  }

  private static AgentTask replaceableTask(TaskStatus status) {
    return AgentTask.builder()
        .id(TASK_ID)
        .conversationId(CONVERSATION_ID)
        .ownerId(OWNER_ID)
        .goalRevision(1L)
        .fence(1L)
        .status(status)
        .goal("总结方案")
        .sessionDigest("digest-1")
        .budgetEpoch(1)
        .workflowBacked(false)
        .hasInFlightExternalAction(false)
        .hasUnknownDelivery(false)
        .hasPendingProposals(false)
        .triggerMessageId(TRIGGER_MSG_ID)
        .build();
  }

  private static void assertConflict(Runnable action) {
    assertThatThrownBy(action::run)
        .isInstanceOfSatisfying(
            BusinessException.class,
            error -> assertThat(error.getCode()).isEqualTo(ErrorCode.OPERATION_CONFLICT));
  }
}
