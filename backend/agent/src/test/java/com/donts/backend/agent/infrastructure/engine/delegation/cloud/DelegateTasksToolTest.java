package com.donts.backend.agent.infrastructure.engine.delegation.cloud;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

import com.donts.backend.agent.application.task.cloud.port.DelegatedTaskStore;
import com.donts.backend.agent.application.task.dto.DelegatedTaskBatch;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.delegation.DelegatedAssignment;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.*;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentJobs;
import com.donts.backend.agent.infrastructure.persistence.task.BackgroundJobMapper;
import com.donts.backend.agent.infrastructure.persistence.task.BackgroundJobRow;
import com.donts.backend.agent.infrastructure.persistence.task.DelegatedTaskMapper;
import com.donts.backend.agent.infrastructure.persistence.task.DelegatedTaskRow;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.ExecutionIdentity;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.tool.ToolCallParam;
import io.agentscope.durable.DurableException;
import java.sql.SQLInvalidAuthorizationSpecException;
import java.sql.SQLTransientException;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CancellationException;
import org.junit.jupiter.api.Test;
import org.springframework.dao.DataAccessResourceFailureException;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.dao.TransientDataAccessResourceException;
import reactor.core.scheduler.Schedulers;

class DelegateTasksToolTest {
  private static final String OWNER = UUID.randomUUID().toString();
  private static final String TASK = UUID.randomUUID().toString();
  private static final String FIRST = UUID.randomUUID().toString();
  private static final String SECOND = UUID.randomUUID().toString();
  private static final Task SOURCE = new Task(OWNER, "conversation", TASK);
  private static final RunLease LEASE =
      RunLease.builder()
          .runId("run")
          .taskId(TASK)
          .conversationId("conversation")
          .ownerId(OWNER)
          .sessionDigest("digest")
          .fencing(1)
          .goalRevision(1)
          .build();

  private final BackgroundJobMapper bindings = mock(BackgroundJobMapper.class);
  private final DelegatedTaskMapper mapper = mock(DelegatedTaskMapper.class);
  private final SuperAgentJobs jobs = mock(SuperAgentJobs.class);
  private final ExecutionIdentity identity = mock(ExecutionIdentity.class);
  private final CloudBackgroundHandoff commands =
      new CloudBackgroundHandoff(bindings, mapper, jobs, identity);

  @Test
  void routerOnlyClassifiesTransientStorageFailuresAndKeepsRecoveryTextPrivate() {
    RuntimeException unavailable =
        new IllegalStateException(new SQLTransientException("sensitive SQL"));
    assertThatThrownBy(
            () ->
                CloudSuperAgentHost.persist(
                    () -> {
                      throw unavailable;
                    }))
        .isInstanceOfSatisfying(
            DurableException.class,
            failure -> {
              assertThat(failure.code()).isEqualTo(DurableException.Code.UNAVAILABLE);
              assertThat(failure.getMessage()).doesNotContain("sensitive SQL");
            });
    for (RuntimeException rejected :
        List.of(
            new BusinessException(ErrorCode.NOT_FOUND),
            new CancellationException(),
            new DurableException(DurableException.Code.FENCED, "fenced"),
            new TransientDataAccessResourceException("wrapped", new CancellationException()),
            new DataAccessResourceFailureException(
                "denied", new SQLInvalidAuthorizationSpecException("denied", "28P01")),
            new DataIntegrityViolationException("invalid row"))) {
      assertThatThrownBy(
              () ->
                  CloudSuperAgentHost.persist(
                      () -> {
                        throw rejected;
                      }))
          .isSameAs(rejected);
    }
  }

  @Test
  void immediateReceiptIsOrderedAndDoesNotContainPrivateContextOrResults() {
    var tasks = mock(DelegatedTaskStore.class);
    var first = DelegatedTaskView.builder().id(FIRST).goal("甲").status("running").build();
    var second = DelegatedTaskView.builder().id(SECOND).goal("乙").status("running").build();
    var assignments =
        List.of(
            new DelegatedAssignment("甲", "私有内容", null), new DelegatedAssignment("乙", null, null));
    when(tasks.start(LEASE, "batch", assignments))
        .thenReturn(
            new DelegatedTaskBatch(List.of(first, second), true, Set.of()),
            new DelegatedTaskBatch(List.of(first, second), false, Set.of()));
    when(bindings.owned(OWNER, TASK, FIRST)).thenReturn(row(FIRST, "running", null));
    when(bindings.batch(OWNER, TASK, "dispatch"))
        .thenReturn(
            List.of(
                DelegatedTaskRow.builder().id(FIRST).goal("甲").contextText("私有内容").build(),
                DelegatedTaskRow.builder().id(SECOND).goal("乙").build()));
    var definition = new DelegateTasksTool(tasks, commands, Schedulers.immediate()).tool(LEASE);
    var args =
        Map.<String, Object>of(
            "assignments", List.of(Map.of("goal", "甲", "context", "私有内容"), Map.of("goal", "乙")));
    var use = new ToolUseBlock("batch", AgentToolNames.DELEGATE_TASKS, args);
    var call = ToolCallParam.builder().toolUseBlock(use).input(args).build();
    for (int i = 0; i < 2; i++) {
      var response = definition.callAsync(call).block(Duration.ofSeconds(2));
      String body = ((TextBlock) response.getOutput().getFirst()).getText();
      assertThat(body)
          .contains("accepted", "running")
          .containsSubsequence(FIRST, SECOND)
          .doesNotContain("私有内容", "digest", "dispatch");
    }
    verify(jobs)
        .start(
            SOURCE,
            "dispatch",
            List.of(
                new Assignment(FIRST, assignments.getFirst()),
                new Assignment(SECOND, assignments.getLast())));
    verifyNoMoreInteractions(jobs);
  }

  @Test
  void aMixedReceiptOnlyGivesTheModelResultsFromAlreadyConsumedBatches() {
    var tasks = mock(DelegatedTaskStore.class);
    var received =
        DelegatedTaskView.builder()
            .id(FIRST)
            .goal("编号")
            .status("succeeded")
            .summary("已汇报 PK-35")
            .build();
    var pending =
        DelegatedTaskView.builder()
            .id(SECOND)
            .goal("月份")
            .status("succeeded")
            .summary("未汇报 2024-03")
            .truncated(true)
            .build();
    when(tasks.start(eq(LEASE), eq("check"), any()))
        .thenReturn(new DelegatedTaskBatch(List.of(received, pending), false, Set.of(SECOND)));
    var args =
        Map.<String, Object>of("assignments", List.of(Map.of("goal", "编号"), Map.of("goal", "月份")));
    var use = new ToolUseBlock("check", AgentToolNames.DELEGATE_TASKS, args);
    var call = ToolCallParam.builder().toolUseBlock(use).input(args).build();
    var tool = new DelegateTasksTool(tasks, commands, Schedulers.immediate()).tool(LEASE);
    var response = tool.callAsync(call).block(Duration.ofSeconds(2));
    assertThat(((TextBlock) response.getOutput().getFirst()).getText())
        .contains("accepted", "reporting", "自动汇报", "已汇报 PK-35")
        .doesNotContain("未汇报 2024-03", "\"truncated\":true", "finished");
    verifyNoInteractions(bindings, jobs);
  }

  @Test
  void finishedReceiptOnlyReturnsSuccessfulEvidenceAndPromisesNoFurtherWake() {
    var tasks = mock(DelegatedTaskStore.class);
    var done =
        DelegatedTaskView.builder()
            .id(FIRST)
            .goal("编号")
            .status("succeeded")
            .summary("装箱编号 PK-35")
            .truncated(true)
            .build();
    var cancelled =
        DelegatedTaskView.builder()
            .id(SECOND)
            .goal("月份")
            .status("cancelled")
            .summary("内部取消原因")
            .errorMessage("诊断信息")
            .build();
    when(tasks.start(eq(LEASE), eq("replay"), any()))
        .thenReturn(new DelegatedTaskBatch(List.of(done, cancelled), false, Set.of()));
    var args =
        Map.<String, Object>of(
            "assignments", List.of(Map.of("goal", "编号", "context", "私有内容"), Map.of("goal", "月份")));
    var use = new ToolUseBlock("replay", AgentToolNames.DELEGATE_TASKS, args);
    var call = ToolCallParam.builder().toolUseBlock(use).input(args).build();
    var tool = new DelegateTasksTool(tasks, commands, Schedulers.immediate()).tool(LEASE);
    var response = tool.callAsync(call).block(Duration.ofSeconds(2));
    assertThat(((TextBlock) response.getOutput().getFirst()).getText())
        .contains("finished", "装箱编号 PK-35", "\"truncated\":true", "cancelled")
        .containsSubsequence(FIRST, SECOND)
        .doesNotContain("自动汇报", "私有内容", "内部取消原因", "诊断信息");
    verifyNoInteractions(bindings, jobs);
  }

  @Test
  void replaysOriginalBatchOnceEvenWhenSomeMembersWereCancelledBeforeConfirmation() {
    var first = row(FIRST, "running", null);
    var second = row(SECOND, "running", null);
    when(bindings.pending("")).thenReturn(List.of(second, first));
    when(bindings.batch(OWNER, TASK, "dispatch"))
        .thenReturn(
            List.of(
                DelegatedTaskRow.builder().id(FIRST).goal("任务1").status("cancelled").build(),
                DelegatedTaskRow.builder().id(SECOND).goal("任务2").build()));
    commands.flush();
    verify(jobs).recoverReads(any());
    verify(jobs)
        .start(
            SOURCE,
            "dispatch",
            List.of(
                new Assignment(FIRST, new DelegatedAssignment("任务1", null, null)),
                new Assignment(SECOND, new DelegatedAssignment("任务2", null, null))));
    verifyNoMoreInteractions(jobs);
  }

  @Test
  void readRecoveryOnlyVisitsConfirmedJobsAndContinuesAfterAnUnavailableConversation() {
    when(bindings.confirmed(""))
        .thenReturn(List.of(row(FIRST, "running", "a"), row(SECOND, "running", "b")));
    doAnswer(
            call -> {
              call.getArgument(0, Runnable.class).run();
              return null;
            })
        .when(jobs)
        .recoverReads(any());
    doThrow(new IllegalStateException("temporary"))
        .when(jobs)
        .reconcileRead(new Job(SOURCE, FIRST, "a"));
    commands.flush();
    verify(jobs).reconcileRead(new Job(SOURCE, SECOND, "b"));
    verify(jobs, never()).start(any(), any(), any());
  }

  @Test
  void failedHandoffsOnFirstPageDoNotStarveOtherConversations() {
    var queued = row(FIRST, "running", null);
    var second =
        BackgroundJobRow.builder()
            .ownerId(OWNER)
            .taskId(TASK)
            .conversationId("conversation")
            .dispatchId("next")
            .childId(SECOND)
            .status("running")
            .build();
    when(bindings.pending(""))
        .thenReturn(java.util.Collections.nCopies(BackgroundJobMapper.PAGE_SIZE, queued));
    when(bindings.pending("dispatch")).thenReturn(List.of(second));
    when(bindings.pendingStops(""))
        .thenReturn(
            java.util.stream.IntStream.range(0, BackgroundJobMapper.PAGE_SIZE)
                .mapToObj(String::valueOf)
                .toList());
    when(bindings.pendingStops("47")).thenReturn(List.of("48"));
    when(jobs.start(eq(SOURCE), eq("dispatch"), any()))
        .thenThrow(new IllegalStateException("transient"));
    commands.flush();
    verify(jobs).start(eq(SOURCE), eq("next"), any());
    verify(bindings).stopping("48");
  }

  @Test
  void instructionsAreBoundToOwnerChildAndOriginalDevice() {
    var active = row(FIRST, "running", "job");
    when(bindings.owned(OWNER, TASK, FIRST)).thenReturn(active);
    when(identity.isActive(new ExecutionIdentity.SessionReference(OWNER, "digest")))
        .thenReturn(false, true);
    assertThatThrownBy(() -> commands.steer("other", TASK, FIRST, "op", "补充"))
        .isInstanceOfSatisfying(
            BusinessException.class, ex -> assertThat(ex.getCode()).isEqualTo(ErrorCode.NOT_FOUND));
    assertThatThrownBy(() -> commands.steer(OWNER, TASK, FIRST, "op", "补充"))
        .isInstanceOfSatisfying(
            BusinessException.class,
            ex -> assertThat(ex.getCode()).isEqualTo(ErrorCode.OPERATION_CONFLICT));
    verifyNoInteractions(jobs);
    var target = DelegatedTaskRow.builder().id(FIRST).goal("目标").status("running").build();
    when(mapper.findOwned(OWNER, TASK, FIRST)).thenReturn(target);
    assertThat(commands.steer(OWNER, TASK, FIRST, "op", "补充")).isEqualTo(target.view());
    verify(jobs).steer(new Job(SOURCE, FIRST, "job"), "steer:" + FIRST + ":op", "补充");
    when(bindings.owned(OWNER, TASK, FIRST)).thenReturn(row(FIRST, "succeeded", "job"));
    when(jobs.steer(new Job(SOURCE, FIRST, "job"), "steer:" + FIRST + ":op2", "迟到"))
        .thenThrow(new BusinessException(ErrorCode.OPERATION_CONFLICT));
    assertThatThrownBy(() -> commands.steer(OWNER, TASK, FIRST, "op2", "迟到"))
        .isInstanceOfSatisfying(
            BusinessException.class,
            ex -> assertThat(ex.getCode()).isEqualTo(ErrorCode.OPERATION_CONFLICT));
    verify(jobs).steer(new Job(SOURCE, FIRST, "job"), "steer:" + FIRST + ":op2", "迟到");
    verifyNoMoreInteractions(jobs);
  }

  @Test
  void cancellationIsRecoverableAndTouchesOnlyTheStoppedJob() {
    var stopped = row(FIRST, "cancelled", "job");
    when(bindings.stopping(FIRST)).thenReturn(stopped);
    when(bindings.pendingStops("")).thenReturn(List.of(FIRST));
    doThrow(new IllegalStateException("temporary")).doNothing().when(jobs).cancel(any(), any());
    commands.cancel(FIRST);
    verify(bindings, never()).stopped(any(), any());
    commands.flush();
    verify(jobs).recoverReads(any());
    verify(bindings).stopped(FIRST, "job");
    verify(jobs, times(2)).cancel(new Job(SOURCE, FIRST, "job"), "stop:" + FIRST);
    verifyNoMoreInteractions(jobs);
  }

  @Test
  void materialIdsOnlyComeFromRecognizedReadOutputs() {
    String json = "{\"data\":{\"ref\":{\"materialId\":\"" + FIRST + "\"}}}";
    assertThat(CloudReadEvidence.extractMaterialId(AgentToolNames.READ_REF, json)).isEqualTo(FIRST);
    assertThat(CloudReadEvidence.extractMaterialId(AgentToolNames.SEARCH, json)).isNull();
    assertThat(CloudReadEvidence.extractMaterialId(AgentToolNames.READ_DOC, "{")).isNull();
  }

  private static BackgroundJobRow row(String child, String status, String job) {
    return BackgroundJobRow.builder()
        .ownerId(OWNER)
        .conversationId("conversation")
        .taskId(TASK)
        .runId("run")
        .goalRevision(1)
        .fencing(1)
        .childId(child)
        .sessionDigest("digest")
        .status(status)
        .eligible(true)
        .dispatchId("dispatch")
        .jobId(job)
        .build();
  }
}
