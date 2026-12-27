package com.donts.backend.agent.infrastructure.engine.durable.cloud;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.task.cloud.TaskCoordinator;
import io.agentscope.durable.DurableJson;
import io.agentscope.durable.DurableRuntime;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.SessionSpec;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.HarnessAdapter;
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
    CloudTaskAdapter adapter = mock(CloudTaskAdapter.class);
    when(adapter.capabilities())
        .thenReturn(
            new HarnessAdapter.Capabilities(
                CloudTaskHandoff.BINDING.stateVersion(),
                HarnessAdapter.RecoveryBoundary.CHECKPOINT,
                HarnessAdapter.EventDelivery.DELTA,
                false,
                List.of("text")));
    doAnswer(
            invocation -> {
              entered.countDown();
              try {
                release.await();
              } catch (InterruptedException cancelled) {
                interrupted.set(true);
              }
              return null;
            })
        .when(adapter)
        .execute(any());
    try (SessionBackend backend = LocalBackend.open(root);
        DurableRuntime runtime =
            new CloudRuntimeConfiguration().agentDurableRuntime(backend, adapter, List.of())) {
      CloudRuntimeLifecycle lifecycle =
          new CloudRuntimeLifecycle(
              runtime, List.of(), mock(TaskCoordinator.class), mock(TaskScheduler.class));
      backend.create(new SessionSpec(session, CloudTaskHandoff.BINDING, null));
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
        assertThat(lifecycle.isRunning()).isFalse();
      } finally {
        release.countDown();
      }
    }
  }
}
