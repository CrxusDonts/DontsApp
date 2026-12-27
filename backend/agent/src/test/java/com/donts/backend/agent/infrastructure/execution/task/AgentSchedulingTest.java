package com.donts.backend.agent.infrastructure.execution.task;

import static org.assertj.core.api.Assertions.*;
import static org.mockito.Mockito.*;

import com.donts.backend.agent.application.execution.LoopProgressGuard;
import com.donts.backend.agent.application.execution.cloud.TaskDelivery;
import com.donts.backend.agent.application.execution.cloud.TaskRunner;
import com.donts.backend.agent.application.execution.cloud.port.DocumentWorkflowRunner;
import com.donts.backend.agent.application.task.cloud.TaskCoordinator;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.AgentEngine;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.application.task.port.TaskStreamStore;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelGate;
import com.donts.backend.identity.api.ExecutionIdentity;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.ObjectProvider;

class AgentSchedulingTest {
  @SuppressWarnings("unchecked")
  private static TaskRunner runner(
      TaskCoordinator tasks, AgentEngine engine, ExecutionIdentity identity) {
    TaskDelivery delivery = mock(TaskDelivery.class);
    when(delivery.ensureRequirements(any())).thenReturn(List.of());
    when(tasks.loadRunInput(any()))
        .thenAnswer(inv -> RunInput.builder().lease(inv.getArgument(0)).goal("goal").build());
    ObjectProvider<DocumentWorkflowRunner> workflows = mock(ObjectProvider.class);
    return new TaskRunner(
        tasks, delivery, engine, workflows, identity, mock(LoopProgressGuard.class), null, null);
  }

  @Test
  void independentControlObservesRevocationWhenTaskIsBlocked() throws Exception {
    TaskBudgetStore budgets = mock(TaskBudgetStore.class);
    ExecutionIdentity identity = mock(ExecutionIdentity.class);
    when(identity.isActive(any())).thenReturn(false);
    RunLease lease = RunLease.builder().ownerId("owner").sessionDigest("session").build();
    CountDownLatch stopped = new CountDownLatch(1);
    try (AgentRunGuard keeper = new AgentRunGuard(budgets, identity);
        AutoCloseable active = keeper.start(lease, () -> {}, reason -> stopped.countDown())) {
      assertThat(stopped.await(2, TimeUnit.SECONDS)).isTrue();
    }
  }

  @Test
  void rejectsAfterDefaultConcurrencyAndQueueCapacityAndReleasesCancelledQueue() throws Exception {
    int concurrency = BoundedAgentIo.DEFAULT_MAX_CONCURRENCY;
    int queueCapacity = BoundedAgentIo.DEFAULT_QUEUE_CAPACITY;
    assertThat(concurrency).isEqualTo(32);
    assertThat(queueCapacity).isEqualTo(256);
    CountDownLatch started = new CountDownLatch(concurrency);
    CountDownLatch release = new CountDownLatch(1);
    try (BoundedAgentIo io = new BoundedAgentIo()) {
      for (int i = 0; i < concurrency; i++) {
        io.submit(
            () -> {
              started.countDown();
              try {
                release.await();
              } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
              }
            });
      }
      assertThat(started.await(3, TimeUnit.SECONDS)).isTrue();
      assertThat(io.getActiveCount()).isEqualTo(concurrency);
      java.util.List<java.util.concurrent.Future<?>> queued = new java.util.ArrayList<>();
      for (int i = 0; i < queueCapacity; i++) {
        queued.add(io.submit(() -> {}));
      }
      assertThatThrownBy(() -> io.submit(() -> {}))
          .isInstanceOf(java.util.concurrent.RejectedExecutionException.class);
      queued.getFirst().cancel(true);
      assertThatCode(() -> io.submit(() -> {})).doesNotThrowAnyException();
      release.countDown();
    }
  }

  @Test
  void guardToleratesTransientErrorsResetsOnRecoveryAndStopsImmediatelyOnFatalError()
      throws Exception {
    TaskBudgetStore budgets = mock(TaskBudgetStore.class);
    ExecutionIdentity identity = mock(ExecutionIdentity.class);
    when(identity.isActive(any())).thenReturn(true);
    RunLease lease =
        RunLease.builder()
            .ownerId("owner")
            .taskId("t-lease")
            .runId("r-1")
            .sessionDigest("s")
            .build();

    // 1. 连续 2 次瞬时依赖异常不中止运行；第 3 次恢复成功后重置计数，再遇 1 次瞬时异常仍继续运行。
    java.util.concurrent.atomic.AtomicInteger ticks =
        new java.util.concurrent.atomic.AtomicInteger();
    CountDownLatch fourthTick = new CountDownLatch(1);
    when(budgets.remainingReadOnly(lease))
        .thenAnswer(
            inv -> {
              int n = ticks.incrementAndGet();
              if (n == 1 || n == 2) {
                throw new RuntimeException("transient db hiccup");
              }
              if (n == 4) {
                fourthTick.countDown();
                throw new RuntimeException("transient hiccup after reset");
              }
              return new com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining(
                  60_000L, 10);
            });
    java.util.concurrent.atomic.AtomicReference<String> stopReason =
        new java.util.concurrent.atomic.AtomicReference<>();
    try (AgentRunGuard keeper = new AgentRunGuard(budgets, identity);
        AutoCloseable active = keeper.start(lease, () -> {}, stopReason::set)) {
      assertThat(fourthTick.await(6, TimeUnit.SECONDS)).isTrue();
      assertThat(stopReason.get()).isNull();
    }

    // 2. 明确失租（AGENT_LEASE_LOST）立即触发 execution_stopped，不等待宽限重试。
    TaskBudgetStore fatalBudgets = mock(TaskBudgetStore.class);
    when(fatalBudgets.remainingReadOnly(lease))
        .thenThrow(
            new com.donts.backend.common.error.BusinessException(
                com.donts.backend.common.error.ErrorCode.AGENT_LEASE_LOST));
    CountDownLatch fatalStopped = new CountDownLatch(1);
    java.util.concurrent.atomic.AtomicReference<String> fatalReason =
        new java.util.concurrent.atomic.AtomicReference<>();
    try (AgentRunGuard keeper = new AgentRunGuard(fatalBudgets, identity);
        AutoCloseable active =
            keeper.start(
                lease,
                () -> {},
                reason -> {
                  fatalReason.set(reason);
                  fatalStopped.countDown();
                })) {
      assertThat(fatalStopped.await(2, TimeUnit.SECONDS)).isTrue();
      assertThat(fatalReason.get()).isEqualTo("execution_stopped");
    }

    // 3. 连续 3 次瞬时异常超过阈值（> 2）触发 execution_interrupted。
    TaskBudgetStore failingBudgets = mock(TaskBudgetStore.class);
    when(failingBudgets.remainingReadOnly(lease))
        .thenThrow(new RuntimeException("persistent db down"));
    CountDownLatch thresholdStopped = new CountDownLatch(1);
    java.util.concurrent.atomic.AtomicReference<String> thresholdReason =
        new java.util.concurrent.atomic.AtomicReference<>();
    try (AgentRunGuard keeper = new AgentRunGuard(failingBudgets, identity);
        AutoCloseable active =
            keeper.start(
                lease,
                () -> {},
                reason -> {
                  thresholdReason.set(reason);
                  thresholdStopped.countDown();
                })) {
      assertThat(thresholdStopped.await(5, TimeUnit.SECONDS)).isTrue();
      assertThat(thresholdReason.get()).isEqualTo("execution_interrupted");
    }
  }

  @Test
  void validatesOwnershipWhileAllToolWorkersAreBlocked() throws Exception {
    TaskBudgetStore budgets = mock(TaskBudgetStore.class);
    ExecutionIdentity identity = mock(ExecutionIdentity.class);
    when(identity.isActive(any())).thenReturn(true);
    RunLease lease = RunLease.builder().ownerId("owner").sessionDigest("session").build();
    CountDownLatch started = new CountDownLatch(8);
    CountDownLatch release = new CountDownLatch(1);
    try (BoundedAgentIo io = new BoundedAgentIo();
        AgentRunGuard keeper = new AgentRunGuard(budgets, identity);
        AutoCloseable active = keeper.start(lease, () -> {}, reason -> {})) {
      for (int i = 0; i < 8; i++) {
        io.submit(
            () -> {
              started.countDown();
              try {
                release.await();
              } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
              }
            });
      }
      assertThat(started.await(2, TimeUnit.SECONDS)).isTrue();
      verify(budgets, timeout(3000).atLeast(2)).remainingReadOnly(lease);
      release.countDown();
    }
  }

  @Test
  void cancellingRunningBlockingIoInterruptsTheActualVirtualThread() throws Exception {
    CountDownLatch started = new CountDownLatch(1);
    CountDownLatch interrupted = new CountDownLatch(1);
    try (BoundedAgentIo io = new BoundedAgentIo()) {
      java.util.concurrent.Future<?> operation =
          io.submit(
              () -> {
                started.countDown();
                try {
                  new CountDownLatch(1).await();
                } catch (InterruptedException expected) {
                  interrupted.countDown();
                  Thread.currentThread().interrupt();
                }
              });
      assertThat(started.await(1, TimeUnit.SECONDS)).isTrue();
      operation.cancel(true);
      assertThat(interrupted.await(2, TimeUnit.SECONDS)).isTrue();
    }
  }

  @Test
  void modelAdmissionIsBoundedAndCancelledWaiterNeverReceivesPermit() {
    AgentModelGate gate = new AgentModelGate();
    java.util.List<AutoCloseable> active = new java.util.ArrayList<>();
    for (int i = 0; i < 4; i++) {
      active.add(gate.acquire().block(Duration.ofSeconds(1)));
    }
    java.util.List<reactor.core.Disposable> waiting = new java.util.ArrayList<>();
    for (int i = 0; i < 64; i++) {
      waiting.add(gate.acquire().subscribe());
    }
    assertThatThrownBy(() -> gate.acquire().block(Duration.ofSeconds(1)))
        .isInstanceOf(java.util.concurrent.RejectedExecutionException.class);
    waiting.getFirst().dispose();
    assertThatCode(() -> gate.acquire().subscribe().dispose()).doesNotThrowAnyException();
    waiting.forEach(reactor.core.Disposable::dispose);
    active.forEach(
        permit -> {
          try {
            permit.close();
          } catch (Exception e) {
            throw new IllegalStateException(e);
          }
        });
  }

  @Test
  void cancelledQueuedModelNeverReservesOrDispatches() {
    com.donts.backend.agent.application.model.cloud.TaskModelSelections selections =
        mock(com.donts.backend.agent.application.model.cloud.TaskModelSelections.class);
    com.donts.backend.agent.infrastructure.engine.model.provider.AgentModelFactory factory =
        mock(com.donts.backend.agent.infrastructure.engine.model.provider.AgentModelFactory.class);
    RunLease lease = RunLease.builder().ownerId("owner").build();
    com.donts.backend.agent.application.model.dto.ModelRequestBinding binding =
        com.donts.backend.agent.application.model.dto.ModelRequestBinding.builder()
            .options(com.donts.backend.agent.application.model.dto.ModelExecutionOptions.defaults())
            .remaining(
                new com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining(
                    600000, 100))
            .requestId("request")
            .dispatchAllowed(true)
            .build();
    when(selections.beginRequest(eq(lease), anyString(), eq(false))).thenReturn(binding);
    io.agentscope.core.model.Model target = mock(io.agentscope.core.model.Model.class);
    when(factory.createBound(eq(binding), any())).thenReturn(target);
    when(target.stream(anyList(), anyList(), any()))
        .thenReturn(reactor.core.publisher.Flux.never());
    com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel model =
        new com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel(
            selections, factory, lease);
    model.setModelGate(new AgentModelGate());
    java.util.List<reactor.core.Disposable> active = new java.util.ArrayList<>();
    for (int i = 0; i < 4; i++) {
      active.add(
          model.stream(
                  java.util.List.of(),
                  java.util.List.of(),
                  io.agentscope.core.model.GenerateOptions.builder().build())
              .subscribe());
    }
    reactor.core.Disposable queued =
        model.stream(
                java.util.List.of(),
                java.util.List.of(),
                io.agentscope.core.model.GenerateOptions.builder().build())
            .subscribe();
    queued.dispose();
    verify(selections, times(4)).beginRequest(eq(lease), anyString(), eq(false));
    active.forEach(reactor.core.Disposable::dispose);
    verify(selections, times(4)).endRequest(lease, "request");
  }

  @Test
  void controlDependencyInterruptionDoesNotHideIndependentModelFailure() throws Exception {
    TaskCoordinator tasks = mock(TaskCoordinator.class);
    TaskBudgetStore budgets = mock(TaskBudgetStore.class);
    TaskStreamStore streams = mock(TaskStreamStore.class);
    AgentEngine engine = mock(AgentEngine.class);
    ExecutionIdentity identity = mock(ExecutionIdentity.class);
    AgentRunGuard keeper = mock(AgentRunGuard.class);
    RunLease lease = RunLease.builder().ownerId("owner").sessionDigest("session").build();
    when(identity.isActive(any())).thenReturn(true);
    when(keeper.start(eq(lease), any(), any()))
        .thenAnswer(
            invocation -> {
              java.util.function.Consumer<String> callback = invocation.getArgument(2);
              callback.accept("execution_interrupted");
              return (AgentRunGuard.Handle) () -> {};
            });
    when(engine.execute(argThat(in -> in != null && lease.equals(in.lease())), any(), any(), any()))
        .thenThrow(new IllegalStateException("model failure"));
    AgentWorker worker = new AgentWorker(streams, runner(tasks, engine, identity), keeper);
    worker.execute(lease, () -> {}, () -> {});
    verify(tasks).finish(lease, null, "model_execution_failed");
  }

  @Test
  void cancelledWorkerClearsInterruptBeforeFencedFinish() throws Exception {
    TaskCoordinator coordinator = mock(TaskCoordinator.class);
    TaskBudgetStore budgets = mock(TaskBudgetStore.class);
    TaskStreamStore streams = mock(TaskStreamStore.class);
    AgentEngine engine = mock(AgentEngine.class);
    ExecutionIdentity identity = mock(ExecutionIdentity.class);
    when(identity.isActive(any())).thenReturn(true);
    var lease = RunLease.builder().ownerId("owner").sessionDigest("session").taskId("task").build();
    CountDownLatch entered = new CountDownLatch(1);
    CountDownLatch finished = new CountDownLatch(1);
    java.util.concurrent.atomic.AtomicBoolean interruptedAtFinish =
        new java.util.concurrent.atomic.AtomicBoolean(true);
    when(engine.execute(argThat(in -> in != null && lease.equals(in.lease())), any(), any(), any()))
        .thenAnswer(
            call -> {
              entered.countDown();
              try {
                new CountDownLatch(1).await();
              } catch (InterruptedException expected) {
                Thread.currentThread().interrupt();
                throw new java.util.concurrent.CancellationException();
              }
              return null;
            });
    doAnswer(
            call -> {
              interruptedAtFinish.set(Thread.currentThread().isInterrupted());
              finished.countDown();
              return null;
            })
        .when(coordinator)
        .finish(eq(lease), isNull(), anyString());
    try (AgentRunGuard keeper = new AgentRunGuard(budgets, identity)) {
      AgentWorker worker = new AgentWorker(streams, runner(coordinator, engine, identity), keeper);
      Thread thread = Thread.startVirtualThread(() -> worker.execute(lease, () -> {}, () -> {}));
      try {
        assertThat(entered.await(3, TimeUnit.SECONDS)).isTrue();
        thread.interrupt();
        assertThat(finished.await(2, TimeUnit.SECONDS)).isTrue();
        assertThat(interruptedAtFinish.get()).isFalse();
      } finally {
        thread.interrupt();
        thread.join(2000);
      }
    }
  }

  @Test
  void keeperCloseWaitsForAlreadyRunningStopCallback() throws Exception {
    TaskBudgetStore budgets = mock(TaskBudgetStore.class);
    ExecutionIdentity identity = mock(ExecutionIdentity.class);
    when(identity.isActive(any())).thenReturn(false);
    var lease = RunLease.builder().ownerId("owner").sessionDigest("session").build();
    CountDownLatch entered = new CountDownLatch(1);
    CountDownLatch release = new CountDownLatch(1);
    try (AgentRunGuard keeper = new AgentRunGuard(budgets, identity)) {
      AutoCloseable active =
          keeper.start(
              lease,
              () -> {},
              reason -> {
                entered.countDown();
                try {
                  release.await();
                } catch (InterruptedException e) {
                  Thread.currentThread().interrupt();
                }
              });
      assertThat(entered.await(2, TimeUnit.SECONDS)).isTrue();
      try (var executor = java.util.concurrent.Executors.newVirtualThreadPerTaskExecutor()) {
        var closing =
            executor.submit(
                () -> {
                  active.close();
                  return null;
                });
        Thread.sleep(100);
        assertThat(closing.isDone()).isFalse();
        release.countDown();
        closing.get(2, TimeUnit.SECONDS);
      } finally {
        release.countDown();
      }
    }
  }
}
