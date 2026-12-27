package com.donts.backend.agent.infrastructure.engine.durable.cloud;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.task.cloud.TaskCoordinator;
import com.donts.backend.agent.application.task.cloud.port.TaskStore;
import com.donts.backend.agent.domain.task.cloud.model.AgentTask;
import com.donts.backend.agent.infrastructure.execution.task.AgentWorker;
import com.donts.backend.agent.infrastructure.persistence.task.TaskMapper;
import io.agentscope.durable.DurableJson;
import io.agentscope.durable.DurableRuntime;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.SessionSpec;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.DurableTypes.TurnReceipt;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.SessionBackend;
import io.agentscope.extensions.durable.jdbc.LocalBackend;
import java.nio.file.Path;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.scheduling.TaskScheduler;

class CloudRuntimeLifecycleTest {
  @Test
  void drainsInFlightCommitBeforeSpringClosesDependencies(@TempDir Path root) throws Exception {
    SessionKey session = new SessionKey("owner", "conversation");
    ThreadKey thread = new ThreadKey(session, "main");
    CountDownLatch entered = new CountDownLatch(1);
    CountDownLatch release = new CountDownLatch(1);
    AtomicBoolean interrupted = new AtomicBoolean();
    TaskStore tasks = mock(TaskStore.class);
    TaskCoordinator coordinator = mock(TaskCoordinator.class);
    AgentTask replaced = mock(AgentTask.class);
    when(replaced.conversationId()).thenReturn(session.sessionId());
    when(replaced.supersededByTaskId()).thenReturn("next-task");
    doAnswer(
            invocation -> {
              entered.countDown();
              try {
                release.await();
              } catch (InterruptedException cancelled) {
                interrupted.set(true);
              }
              return replaced;
            })
        .when(tasks)
        .loadAggregate(session.namespace(), "task");
    try (SessionBackend backend = LocalBackend.open(root);
        DurableRuntime runtime =
            new CloudRuntimeConfiguration()
                .agentDurableRuntime(
                    new CloudTaskAdapter(
                        coordinator,
                        tasks,
                        mock(TaskMapper.class),
                        mock(AgentWorker.class),
                        backend),
                    List.of())) {
      CloudRuntimeLifecycle lifecycle =
          new CloudRuntimeLifecycle(runtime, List.of(), coordinator, mock(TaskScheduler.class));
      backend.create(new SessionSpec(session, CloudTaskHandoff.BINDING, null));
      TurnReceipt receipt =
          backend.submit(thread, "t", DurableJson.value(new CloudTaskInput("task", 1)));
      lifecycle.start();
      try {
        assertThat(entered.await(5, TimeUnit.SECONDS)).isTrue();
        assertThat(runtime.drain(Duration.ofMillis(25))).isFalse();
        Thread shutdown = Thread.startVirtualThread(() -> lifecycle.stop());
        assertThat(shutdown.join(Duration.ofMillis(100))).isFalse();
        release.countDown();
        assertThat(shutdown.join(Duration.ofSeconds(3))).isTrue();
        assertThat(interrupted).isFalse();
        assertThat(backend.turn(thread, receipt.turnId()).status()).isEqualTo(TurnStatus.CANCELLED);
        assertThat(lifecycle.isRunning()).isFalse();
      } finally {
        release.countDown();
      }
    }
  }
}
