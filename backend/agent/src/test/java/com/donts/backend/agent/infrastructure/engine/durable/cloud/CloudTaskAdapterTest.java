package com.donts.backend.agent.infrastructure.engine.durable.cloud;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.task.cloud.TaskCoordinator;
import com.donts.backend.agent.application.task.cloud.dto.TaskRunBinding;
import com.donts.backend.agent.application.task.cloud.port.TaskStore;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.cloud.model.AgentTask;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.infrastructure.execution.task.AgentWorker;
import com.donts.backend.agent.infrastructure.persistence.task.TaskHandoffRow;
import com.donts.backend.agent.infrastructure.persistence.task.TaskMapper;
import io.agentscope.core.observation.ActionObservation;
import io.agentscope.core.state.AgentState;
import io.agentscope.core.state.AgentStateStore;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableRuntime;
import io.agentscope.durable.DurableTypes.Lease;
import io.agentscope.durable.DurableTypes.RunStatus;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.HarnessContext;
import io.agentscope.durable.SessionBackend;
import io.agentscope.extensions.durable.jdbc.LocalBackend;
import io.agentscope.harness.agent.observation.StoredActionObservation;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

class CloudTaskAdapterTest {
  private static final ThreadKey MAIN = new ThreadKey(new SessionKey("account", "chat"), "main");
  private static final String KEY = "agent_state";
  private final TaskStore tasks = mock(TaskStore.class);
  private final TaskCoordinator coordinator = mock(TaskCoordinator.class);
  private final AgentWorker worker = mock(AgentWorker.class);
  private final TaskMapper mapper = mock(TaskMapper.class);
  private final List<TaskRunBinding> bindings = new ArrayList<>();
  private AgentTask task;
  private String wakeId;
  @TempDir Path directory;

  @BeforeEach
  void setup() {
    task =
        AgentTask.builder()
            .ownerId("account")
            .conversationId("chat")
            .id("task")
            .sessionDigest("session")
            .status(TaskStatus.QUEUED)
            .goal("问题")
            .goalRevision(1)
            .budgetEpoch(1)
            .build();
    when(tasks.loadAggregate("account", "task")).thenAnswer(invocation -> task);
    when(mapper.pendingHandoffs(""))
        .thenAnswer(
            invocation ->
                List.of(
                    TaskHandoffRow.builder()
                        .ownerId(task.ownerId())
                        .conversationId(task.conversationId())
                        .id(task.id())
                        .wakeId(wakeId)
                        .status(task.status().getCode())
                        .budgetEpoch(task.budgetEpoch())
                        .fence(task.fence())
                        .goalRevision(task.goalRevision())
                        .build()));
    when(coordinator.bindRun(any()))
        .thenAnswer(
            invocation -> {
              TaskRunBinding binding = invocation.getArgument(0);
              bindings.add(binding);
              String currentWake = task.status() == TaskStatus.COMPLETED ? null : wakeId;
              task = task.bindRun(binding.runId(), binding.purpose(currentWake)).next();
              return Optional.of(
                  RunLease.builder()
                      .taskId(task.id())
                      .ownerId(task.ownerId())
                      .conversationId(task.conversationId())
                      .runId(binding.runId())
                      .fencing(task.fence())
                      .sessionDigest(task.sessionDigest())
                      .goalRevision(task.goalRevision())
                      .build());
            });
  }

  @Test
  void reinstatesAnApprovalInTheSameTurnAfterReopeningTheDatabase() {
    doAnswer(
            invocation -> {
              RunLease lease = invocation.getArgument(0);
              AgentStateStore checkpoints = CloudCheckpoint.open(lease);
              if (bindings.size() == 1) {
                checkpoints.save("account", "task", KEY, state("等待回执"));
                task =
                    task.toBuilder()
                        .status(TaskStatus.WAITING_CONFIRMATION)
                        .currentRunId(null)
                        .build();
              } else {
                assertThat(loaded(checkpoints)).isEqualTo("等待回执");
                task = task.toBuilder().status(TaskStatus.COMPLETED).currentRunId(null).build();
              }
              return null;
            })
        .when(worker)
        .execute(any(), any(), any());
    String turn;
    try (SessionBackend backend = LocalBackend.open(directory);
        DurableRuntime runtime = runtime(backend)) {
      turn = submit(backend);
      assertThat(submit(backend)).isEqualTo(turn);
      runtime.tick(MAIN);
      assertThat(backend.turn(MAIN, turn).status()).isEqualTo(TurnStatus.WAITING);
      runtime.tick(MAIN);
      assertThat(bindings).hasSize(1);
      assertThat(backend.run(MAIN, turn, "run_" + bindings.getFirst().runId()).status())
          .isEqualTo(RunStatus.STOPPED);
    }
    task = task.toBuilder().status(TaskStatus.QUEUED).build();
    try (SessionBackend backend = LocalBackend.open(directory);
        DurableRuntime runtime = runtime(backend)) {
      assertThat(submit(backend)).isEqualTo(turn);
      assertThat(submit(backend)).isEqualTo(turn);
      runtime.tick(MAIN);
      assertThat(backend.turn(MAIN, turn).status()).isEqualTo(TurnStatus.SUCCEEDED);
      assertResumed();
      assertThat(backend.run(MAIN, turn, "run_" + bindings.getLast().runId()).status())
          .isEqualTo(RunStatus.COMPLETED);
      assertThat(backend.runs(MAIN, turn, null, 10).items()).hasSize(2);
    }
  }

  @Test
  void approvalAfterBackgroundWakeResumesOnlyTheNewMainTurn() {
    CloudTaskInput input =
        new CloudTaskInput(task.id(), task.budgetEpoch(), task.goalRevision(), "batch", "task:1");
    doAnswer(
            invocation -> {
              AgentStateStore state = CloudCheckpoint.open(invocation.getArgument(0));
              if (wakeId == null) {
                state.save("account", "task", KEY, state("已安排分工"));
                task =
                    task.toBuilder()
                        .status(TaskStatus.COMPLETED)
                        .currentRunId(null)
                        .answer("已安排分工")
                        .build();
                return null;
              }
              if (bindings.size() == 1) {
                assertThat(loaded(state)).isEqualTo("已安排分工");
                state.save("account", "task", KEY, state("修改须确认"));
                task =
                    task.toBuilder()
                        .status(TaskStatus.WAITING_CONFIRMATION)
                        .currentRunId(null)
                        .build();
              } else {
                assertThat(loaded(state)).isEqualTo("修改须确认");
                task = task.toBuilder().status(TaskStatus.COMPLETED).currentRunId(null).build();
              }
              return null;
            })
        .when(worker)
        .execute(any(), any(), any());
    String turn;
    try (SessionBackend backend = LocalBackend.open(directory);
        DurableRuntime runtime = runtime(backend)) {
      String first = submit(backend);
      runtime.tick(MAIN);
      assertThat(backend.turn(MAIN, first).status()).isEqualTo(TurnStatus.SUCCEEDED);
      bindings.clear();
      wakeId = input.wakeId();
      CloudTaskHandoff handoff = new CloudTaskHandoff(mapper, backend);
      handoff.wake(MAIN.session(), input);
      turn = backend.admission(MAIN, wakeId).orElseThrow().turnId();
      runtime.tick(MAIN);
      assertThat(backend.turn(MAIN, turn).status()).isEqualTo(TurnStatus.WAITING);
    }
    task = task.toBuilder().status(TaskStatus.QUEUED).build();
    try (SessionBackend backend = LocalBackend.open(directory);
        DurableRuntime runtime = runtime(backend)) {
      CloudTaskHandoff handoff = new CloudTaskHandoff(mapper, backend);
      handoff.flush();
      handoff.flush();
      runtime.tick(MAIN);
      assertThat(backend.turn(MAIN, turn).status()).isEqualTo(TurnStatus.SUCCEEDED);
      handoff.wake(MAIN.session(), input);
      runtime.tick(MAIN);
      assertThat(backend.admission(MAIN, "task:1")).isPresent();
      assertThat(bindings).allMatch(binding -> wakeId.equals(binding.wakeId()));
      assertResumed();
    }
  }

  @Test
  void reclaimsAnUnreleasedExecutionAndRejectsAStaleCheckpoint() throws Exception {
    AtomicReference<AgentStateStore> stale = new AtomicReference<>();
    doAnswer(
            invocation -> {
              RunLease lease = invocation.getArgument(0);
              AgentStateStore checkpoints = CloudCheckpoint.open(lease);
              if (bindings.size() == 1) {
                stale.set(checkpoints);
                checkpoints.save("account", "task", KEY, state("读取已完成"));
                throw new AssertionError("模拟进程硬退出");
              }
              assertThat(loaded(checkpoints)).isEqualTo("读取已完成");
              task = task.toBuilder().status(TaskStatus.COMPLETED).currentRunId(null).build();
              return null;
            })
        .when(worker)
        .execute(any(), any(), any());
    try (SessionBackend backend = LocalBackend.open(directory)) {
      String turn = interrupt(backend);
      try (SessionBackend next = LocalBackend.open(directory);
          DurableRuntime runtime = runtime(next)) {
        runtime.tick(MAIN);
        assertThat(next.turn(MAIN, turn).status()).isEqualTo(TurnStatus.SUCCEEDED);
        assertResumed();
        assertThatThrownBy(() -> stale.get().save("account", "task", KEY, state("迟到")))
            .isInstanceOfSatisfying(
                DurableException.class,
                failure -> assertThat(failure.code()).isEqualTo(DurableException.Code.FENCED));
      }
    }
  }

  @Test
  void refusesToRepeatAnUnconfirmedCommand() throws Exception {
    doAnswer(
            invocation -> {
              RunLease lease = invocation.getArgument(0);
              AgentStateStore checkpoints = CloudCheckpoint.open(lease);
              ActionObservation action =
                  new ActionObservation(
                      "action",
                      "command",
                      "execute",
                      "agent",
                      "account",
                      lease.runId(),
                      1L,
                      null,
                      ActionObservation.Status.STARTED,
                      null,
                      null,
                      null);
              checkpoints.save(
                  "account", "task", "action_started", new StoredActionObservation(action, null));
              throw new AssertionError("模拟进程硬退出");
            })
        .when(worker)
        .execute(any(), any(), any());
    finishWithAggregate(false);
    String turn;
    try (SessionBackend backend = LocalBackend.open(directory)) {
      turn = interrupt(backend);
      task = task.toBuilder().hasPendingProposals(true).build();
    }
    try (SessionBackend backend = LocalBackend.open(directory);
        DurableRuntime runtime = runtime(backend)) {
      runtime.tick(MAIN);
      assertThat(backend.turn(MAIN, turn).status()).isEqualTo(TurnStatus.FAILED);
      assertThat(task.hasPendingProposals()).isFalse();
      assertThat(task.blocker()).isEqualTo("external_outcome_unknown");
      verify(worker, times(1)).execute(any(), any(), any());
    }
  }

  @ParameterizedTest
  @ValueSource(booleans = {false, true})
  void forcedSettlementRevokesProposalsAndWaitsForTheBusinessReceipt(boolean persisted) {
    doAnswer(
            invocation -> {
              RunLease lease = invocation.getArgument(0);
              task = task.toBuilder().hasPendingProposals(true).build();
              if (persisted) {
                task =
                    task.finish(
                            lease.runId(),
                            lease.fencing(),
                            lease.goalRevision(),
                            null,
                            "approval_required")
                        .next();
              }
              throw new DurableException(DurableException.Code.INVALID, "interrupted before park");
            })
        .when(worker)
        .execute(any(), any(), any());
    // 还未落下业务收尾时模拟一次过期租约。原执行者不能越过围栏确认框架终态。
    finishWithAggregate(!persisted);
    String turn;
    // 手动 tick 不等待生产环境的轮询间隔。第二个宿主可立即领取被围栏挡回的收尾。
    try (SessionBackend backend = LocalBackend.open(directory);
        DurableRuntime runtime =
            adapter(backend).runtimeBuilder(List.of()).releaseDelay(Duration.ZERO).build()) {
      turn = submit(backend);
      runtime.tick(MAIN);
      if (!persisted) {
        assertThat(backend.turn(MAIN, turn).status().terminal()).isFalse();
      }
    }
    try (SessionBackend backend = LocalBackend.open(directory);
        DurableRuntime runtime = runtime(backend)) {
      runtime.tick(MAIN);
      assertThat(backend.turn(MAIN, turn).status()).isEqualTo(TurnStatus.FAILED);
      assertThat(task.status()).isEqualTo(TaskStatus.BLOCKED);
      assertThat(task.blocker()).isEqualTo("execution_interrupted");
      assertThat(task.hasPendingProposals()).isFalse();
      verify(worker, times(1)).execute(any(), any(), any());
    }
  }

  private void finishWithAggregate(boolean skipFirst) {
    AtomicBoolean skipped = new AtomicBoolean(skipFirst);
    doAnswer(
            invocation -> {
              RunLease lease = invocation.getArgument(0);
              if (!skipped.getAndSet(false)) {
                task =
                    task.finish(
                            lease.runId(),
                            lease.fencing(),
                            lease.goalRevision(),
                            null,
                            invocation.getArgument(2))
                        .next();
              }
              return null;
            })
        .when(coordinator)
        .finish(any(), isNull(), anyString());
  }

  @Test
  void closesAnAlreadyCommittedBusinessResultWithoutRunningTheModelAgain() {
    try (SessionBackend backend = LocalBackend.open(directory);
        DurableRuntime runtime = runtime(backend)) {
      String turn = submit(backend);
      task = task.toBuilder().status(TaskStatus.COMPLETED).build();
      org.mockito.Mockito.doReturn(Optional.empty()).when(coordinator).bindRun(any());
      runtime.tick(MAIN);
      assertThat(backend.turn(MAIN, turn).status()).isEqualTo(TurnStatus.SUCCEEDED);
      verify(worker, never()).execute(any(), any(), any());
    }
  }

  private String interrupt(SessionBackend backend) throws InterruptedException {
    String turn = submit(backend);
    Lease claim = backend.claim(MAIN, "lost-host", Duration.ofMillis(450)).orElseThrow();
    HarnessContext context = new HarnessContext(backend, claim, new AtomicBoolean());
    assertThatThrownBy(() -> adapter(backend).execute(context))
        .isInstanceOf(AssertionError.class)
        .hasMessage("模拟进程硬退出");
    Thread.sleep(Math.max(0L, claim.expiresAt() - System.currentTimeMillis()) + 25L);
    return turn;
  }

  private void assertResumed() {
    assertThat(bindings).hasSize(2);
    assertThat(bindings.getLast().runId()).isNotEqualTo(bindings.getFirst().runId());
    assertThat(bindings.getLast().epoch()).isGreaterThan(bindings.getFirst().epoch());
    assertThat(bindings.getLast().budgetEpoch()).isEqualTo(bindings.getFirst().budgetEpoch());
  }

  private String submit(SessionBackend backend) {
    new CloudTaskHandoff(mapper, backend).flush();
    return backend.admission(MAIN, "task:1").orElseThrow().turnId();
  }

  private CloudTaskAdapter adapter(SessionBackend backend) {
    return new CloudTaskAdapter(coordinator, tasks, mapper, worker, backend);
  }

  private DurableRuntime runtime(SessionBackend backend) {
    return new CloudRuntimeConfiguration().agentDurableRuntime(adapter(backend), List.of());
  }

  private static AgentState state(String summary) {
    return AgentState.builder()
        .userId("account")
        .sessionId("previous-run")
        .summary(summary)
        .build();
  }

  private static String loaded(AgentStateStore checkpoints) {
    return checkpoints.get("account", "task", KEY, AgentState.class).orElseThrow().getSummary();
  }
}
