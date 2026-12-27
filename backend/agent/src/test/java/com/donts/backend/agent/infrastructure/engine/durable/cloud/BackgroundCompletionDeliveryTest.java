package com.donts.backend.agent.infrastructure.engine.durable.cloud;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.task.cloud.port.TaskStore;
import com.donts.backend.agent.application.task.dto.BackgroundCompletion.Outcome;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Job;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Result;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Task;
import com.donts.backend.agent.infrastructure.persistence.task.BackgroundJobMapper;
import com.donts.backend.agent.infrastructure.persistence.task.BackgroundJobRow;
import com.donts.backend.agent.infrastructure.persistence.task.TaskMapper;
import com.donts.backend.agent.infrastructure.persistence.task.TaskWake;
import com.donts.backend.agent.infrastructure.persistence.task.TaskWakeMapper;
import com.donts.backend.identity.api.ExecutionIdentity;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.SessionBackend;
import io.agentscope.extensions.durable.jdbc.LocalBackend;
import java.nio.file.Path;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class BackgroundCompletionDeliveryTest {
  private static final SessionKey SESSION = new SessionKey("owner", "chat");
  private static final ThreadKey MAIN = new ThreadKey(SESSION, "main");
  private static final Job JOB = new Job(new Task("owner", "chat", "task"), "child", "job");
  private static final Result RESULT = new Result(JOB, "finished", "succeeded", "通知本身不作为证据", false);
  private static final Outcome DONE = new Outcome("child", "核对第三章", "succeeded", "四份资料", false);
  private static final Outcome CANCELLED = new Outcome("second", "第四章", "cancelled", null, false);
  private final ExecutionIdentity devices = mock(ExecutionIdentity.class);
  private final TaskStore tasks = mock(TaskStore.class);
  private final BackgroundJobMapper jobs = mock(BackgroundJobMapper.class);
  private final TaskWakeMapper mapper = mock(TaskWakeMapper.class);
  private final TaskWake wakeups = new TaskWake(mapper, devices, null);
  @TempDir Path directory;

  @Test
  void coalescesNotificationsAndKeepsOneMainTurnAcrossRestart() {
    when(devices.isActive(any())).thenReturn(true);
    authorize(true);
    when(mapper.outcomes("owner", "task", null))
        .thenReturn(List.of(DONE, new Outcome("second", "第四章", "running", null, false)))
        .thenReturn(List.of(DONE, CANCELLED));
    String turn;
    String key;
    try (SessionBackend backend = LocalBackend.open(directory)) {
      BackgroundCompletionDelivery delivery =
          service(new CloudTaskHandoff(mock(TaskMapper.class), backend));
      delivery.wake(RESULT);
      assertThat(backend.sessions(null, 10)).isEmpty();
      delivery.wake(RESULT);
      key = wakeups.ready("owner", "task");
      turn = backend.admission(MAIN, key).orElseThrow().turnId();
    }
    try (SessionBackend backend = LocalBackend.open(directory)) {
      service(new CloudTaskHandoff(mock(TaskMapper.class), backend)).wake(RESULT);
      assertThat(backend.admission(MAIN, key).orElseThrow().turnId()).isEqualTo(turn);
    }
  }

  @Test
  void revokedChangedCancelledAndAlreadyConsumedWorkCannotReopenTheTask() {
    CloudTaskHandoff handoff = mock(CloudTaskHandoff.class);
    BackgroundCompletionDelivery delivery = service(handoff);
    authorize(true);
    when(mapper.outcomes("owner", "task", null)).thenReturn(List.of(DONE));
    delivery.wake(RESULT);
    when(devices.isActive(any())).thenReturn(true);
    authorize(false);
    delivery.wake(RESULT);
    authorize(true);
    when(mapper.outcomes("owner", "task", null))
        .thenReturn(List.of(CANCELLED))
        .thenReturn(List.of());
    delivery.wake(RESULT);
    delivery.wake(RESULT);
    verify(handoff, never()).wake(any(), any());
  }

  private void authorize(boolean eligible) {
    BackgroundJobRow row =
        BackgroundJobRow.builder()
            .ownerId("owner")
            .conversationId("chat")
            .taskId("task")
            .budgetEpoch(1)
            .goalRevision(1L)
            .jobId("job")
            .childId("child")
            .sessionDigest("device")
            .eligible(eligible)
            .build();
    when(jobs.owned("owner", "task", "child")).thenReturn(row);
  }

  private BackgroundCompletionDelivery service(CloudTaskHandoff handoff) {
    return new BackgroundCompletionDelivery(handoff, tasks, jobs, wakeups, devices);
  }
}
