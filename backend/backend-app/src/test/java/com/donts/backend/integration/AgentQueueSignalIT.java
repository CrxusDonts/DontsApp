package com.donts.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.donts.backend.agent.application.conversation.cloud.ConversationCoordinator;
import com.donts.backend.agent.application.conversation.cloud.port.ConversationDeletionStore;
import com.donts.backend.agent.application.conversation.cloud.port.ConversationStore;
import com.donts.backend.agent.application.execution.cloud.TaskDelivery;
import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.material.port.TaskMaterialStore;
import com.donts.backend.agent.application.task.cloud.TaskCoordinator;
import com.donts.backend.agent.application.task.cloud.dto.EnqueueTaskCommand;
import com.donts.backend.agent.application.task.cloud.dto.TaskRunBinding;
import com.donts.backend.agent.application.task.cloud.port.DelegatedTaskStore;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.application.task.port.TaskStreamStore;
import com.donts.backend.agent.domain.task.delegation.DelegatedAssignment;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.durable.cloud.BackgroundCompletionDelivery;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost;
import com.donts.backend.agent.infrastructure.persistence.checkpoint.DurableSessionRecords;
import com.donts.backend.agent.infrastructure.persistence.mcp.ExternalActionMapper;
import com.donts.backend.agent.infrastructure.persistence.sandbox.SandboxMapper;
import com.donts.backend.agent.infrastructure.persistence.task.BackgroundJobMapper;
import com.donts.backend.agent.infrastructure.persistence.task.TaskBudgetMapper;
import com.donts.backend.agent.infrastructure.persistence.task.TaskMapper;
import com.donts.backend.agent.infrastructure.persistence.task.TaskWake;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import com.donts.backend.identity.api.IdentityApi;
import io.agentscope.durable.DurableJson;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.SessionSpec;
import io.agentscope.durable.DurableTypes.ThreadBinding;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.DurableTypes.ThreadSpec;
import io.agentscope.durable.SessionBackend;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.HexFormat;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

/** 专用 PG 验证真实任务提交与回滚的本进程唤醒。 */
@SpringBootTest(
    webEnvironment = SpringBootTest.WebEnvironment.NONE,
    properties = {"backend.agent.worker-enabled=false", "backend.asset.enabled=false"})
class AgentQueueSignalIT extends ManualTaskRuns {
  @org.springframework.beans.factory.annotation.Autowired
  com.donts.backend.agent.application.model.cloud.ModelProviders modelProviders;

  @Autowired TaskCoordinator tasks;
  @Autowired ConversationCoordinator conversations;
  @Autowired ConversationStore history;
  @Autowired TaskMaterialStore taskMaterials;
  @Autowired TaskStreamStore streams;
  @Autowired TaskDelivery taskDelivery;
  @Autowired com.donts.backend.agent.application.model.cloud.ModelProfiles modelProfiles;
  @Autowired IdentityApi identity;
  @Autowired com.donts.backend.knowledge.api.KnowledgeApi knowledge;
  @Autowired com.donts.backend.agent.application.approval.ApprovalService approvals;
  @Autowired com.donts.backend.agent.application.content.DocumentAuthoringService authoring;
  @Autowired com.donts.backend.agent.application.task.port.TaskFence fence;

  @Autowired
  com.donts.backend.agent.application.conversation.cloud.ConversationDocumentReads documentReads;

  @Autowired com.donts.backend.agent.application.material.KnowledgeMaterials materials;
  @Autowired TaskMapper handoffs;
  @Autowired BackgroundCompletionDelivery reports;
  @Autowired DelegatedTaskStore children;
  @Autowired BackgroundJobMapper jobs;
  @Autowired TaskWake wakes;
  @Autowired TaskBudgetMapper budgets;
  @Autowired TaskBudgetStore charges;
  @Autowired SandboxMapper sandbox;
  @Autowired ExternalActionMapper external;
  @Autowired SessionBackend durable;
  @Autowired DurableSessionRecords durableRecords;
  @Autowired ConversationDeletionStore deletion;
  @Autowired JdbcTemplate jdbc;
  @Autowired PlatformTransactionManager transactionManager;

  @DynamicPropertySource
  static void environment(DynamicPropertyRegistry registry) {
    String url = required("TEST_DATABASE_URL");
    if (!url.matches("jdbc:postgresql://127[.]0[.]0[.]1:[0-9]+/agent_test_[a-f0-9]+")) {
      throw new IllegalStateException("Explicit isolated TEST_DATABASE_URL required");
    }
    registry.add("spring.datasource.url", () -> url);
    registry.add("spring.datasource.username", () -> required("TEST_DATABASE_USER"));
    registry.add("spring.datasource.password", () -> required("TEST_DATABASE_PASSWORD"));
    registry.add("spring.data.redis.host", () -> "127.0.0.1");
    registry.add("spring.data.redis.port", () -> required("TEST_REDIS_PORT"));
    registry.add("spring.data.redis.password", () -> "");
    registry.add(
        "backend.agent.model-settings.master-keys.v1",
        () -> java.util.Base64.getEncoder().encodeToString(new byte[32]));
  }

  private static String required(String name) {
    String value = System.getenv(name);
    if (value == null || value.isBlank()) {
      throw new IllegalStateException("Missing " + name);
    }
    return value;
  }

  private boolean pending(String conversation) {
    TransactionTemplate read = new TransactionTemplate(transactionManager);
    read.setPropagationBehavior(
        org.springframework.transaction.TransactionDefinition.PROPAGATION_REQUIRES_NEW);
    return Boolean.TRUE.equals(
        read.execute(
            status ->
                jdbc.queryForObject(
                    "SELECT EXISTS(SELECT 1 FROM agent_tasks WHERE conversation_id=? AND durable_pending)",
                    Boolean.class,
                    conversation)));
  }

  private SessionReference signedIn() throws Exception {
    String owner =
        identity
            .initialize(
                "queue-" + UUID.randomUUID().toString().substring(0, 12) + "@example.test",
                "isolated-contract-password-2026")
            .id();
    PersonalModelFixture.select(modelProviders, modelProfiles, owner);
    String token = cn.dev33.satoken.stp.StpUtil.getStpLogic().createLoginSession(owner);
    String digest =
        HexFormat.of()
            .formatHex(
                MessageDigest.getInstance("SHA-256")
                    .digest(token.getBytes(StandardCharsets.UTF_8)));
    return new SessionReference(owner, digest);
  }

  @Test
  void aReportCannotOvertakeUserInputWhileTheAfterCommitHandoffIsPaused() throws Exception {
    SessionReference session = signedIn();
    String owner = session.ownerId();
    String chat =
        conversations.createConversation(session, UUID.randomUUID().toString(), null, null).id();
    String parent = enqueue(session, chat, "核对章节");
    var lease = claimRun().orElseThrow();
    var child = completedChild(lease, "核对章节");
    tasks.finish(
        lease,
        taskDelivery.assess(
            tasks.loadRunInput(lease), new EngineRunResult.Completed("已安排核对", java.util.List.of())),
        null);
    String next = enqueue(session, chat, "另一个问题");
    assertThat(pending(chat)).isTrue();
    assertThat(handoffs.pendingHandoffs("")).anyMatch(row -> row.id().equals(next));
    assertThat(handoffs.pendingHandoffs(chat)).noneMatch(row -> row.conversationId().equals(chat));
    assertThat(handoffs.pendingConversationHandoffs("other", chat)).isEmpty();
    String wakeId = wakes.ready(owner, parent);
    reports.wake(child);
    reports.wake(child);
    ThreadKey thread = new ThreadKey(new SessionKey(owner, chat), "main");
    assertThat(pending(chat)).isFalse();
    assertThat(durable.admission(thread, wakeId)).isPresent();
    String accepted = durable.admission(thread, next + ":1").orElseThrow().turnId();
    var first = durable.claim(thread, "first", java.time.Duration.ofSeconds(10)).orElseThrow();
    assertThat(first.turnId()).isEqualTo(accepted);
    tasks.cancel(owner, next);
  }

  @Test
  void backgroundResultsResumeTheSameTaskWithOneApprovalAndOneArchivedReply() throws Exception {
    SessionReference session = signedIn();
    String owner = session.ownerId();
    String chat =
        conversations.createConversation(session, UUID.randomUUID().toString(), null, null).id();
    String task = enqueue(session, chat, "核对资料后修改正文");
    var original = claimRun().orElseThrow();
    var initial = tasks.loadRunInput(original);
    var first = completedChild(original, "第一章");
    var second = completedChild(original, "第二章");
    streams.delta(original, "已安排核对");
    tasks.finish(
        original,
        taskDelivery.assess(initial, new EngineRunResult.Completed("已安排核对", java.util.List.of())),
        null);
    String wakeId = wakes.ready(owner, task);
    assertThat(wakeId).isNotBlank();
    reports.wake(first);
    reports.wake(second);
    long beforeWake = history.snapshot(owner, chat).sequence();
    TaskRunBinding binding = wakeBinding(original, wakeId);
    RunLease resumed = tasks.bindRun(binding).orElseThrow();
    var input = tasks.loadRunInput(resumed);
    assertThat(input.lease().taskId()).isEqualTo(original.taskId());
    assertThat(input.lease().goalRevision()).isEqualTo(original.goalRevision());
    assertThat(input.lease().sessionDigest().equals(original.sessionDigest())).isTrue();
    assertThat(input.goal()).isEqualTo(initial.goal());
    assertThat(input.policy()).isEqualTo(initial.policy());
    assertThat(input.capabilities()).isEqualTo(initial.capabilities());
    assertThat(input.previousOutput()).isEmpty();
    assertThat(input.background().wakeId()).isEqualTo(wakeId);
    assertThat(input.background().outcomes())
        .extracting(item -> item.summary())
        .containsExactly("已核对 第一章", "已核对 第二章");
    assertThat(wakes.ready(owner, task)).isNull();
    var snap = history.snapshot(owner, chat);
    assertThat(snap.messages()).hasSize(1);
    var answer = snap.messages().getFirst();
    assertThat(answer.role()).isEqualTo("assistant");
    assertThat(answer.kind()).isEqualTo("background_reply");
    assertThat(answer.linkedTaskId()).isEqualTo(task);
    assertThat(answer.id()).isEqualTo(wakeId);
    assertThat(answer.content()).isEqualTo("已安排核对");
    var active = snap.tasks().getFirst();
    assertThat(active.wakeStartedAt()).isAfterOrEqualTo(answer.createdAt());
    assertThat(active.messageHistory().items()).isEmpty();
    assertThat(active.status()).isEqualTo("running");
    assertThat(history.events(owner, chat, beforeWake))
        .singleElement()
        .satisfies(
            event -> {
              assertThat(event.kind()).isEqualTo("message");
              assertThat(event.taskId()).isEqualTo(task);
              assertThat(event.payload().task().id()).isEqualTo(task);
              assertThat(event.payload().task().status()).isEqualTo("running");
              assertThat(event.payload().task().wakeStartedAt()).isEqualTo(active.wakeStartedAt());
              assertThat(event.payload().task().answer()).isNull();
              assertThat(event.payload().message()).isEqualTo(answer);
            });
    var doc =
        knowledge.createDocument(
            owner,
            UUID.randomUUID().toString(),
            "章节",
            knowledge.parseMarkdown("初稿", java.util.List.of()).content(),
            null,
            null);
    var edit =
        com.donts.backend.agent.application.content.dto.DocumentEditCommand.builder()
            .documentId(doc.id())
            .baseRevision(doc.revision())
            .title("修订章节")
            .operations(
                java.util.List.of(
                    new com.donts.backend.agent.application.content.dto.DocumentEditOp.ReplaceText(
                        null, "初稿", "核对完成")))
            .build();
    var result =
        authoring.edit(
            resumed,
            "background-edit",
            edit,
            com.donts.backend.agent.domain.task.model.ApprovalMode.DEFAULT,
            null);
    var proposal =
        approvals.inspect(
            owner,
            ((com.donts.backend.agent.application.content.dto.DocumentWriteResult.PendingProposal)
                    result)
                .proposalId());
    tasks.finish(resumed, null, "approval_required");
    assertThat(tasks.findView(owner, task).orElseThrow().status())
        .isEqualTo("waiting_confirmation");
    approvals.confirm(session, proposal.id(), UUID.randomUUID().toString(), proposal.digest());
    assertThat(handoffs.pendingConversationHandoffs(owner, chat).getFirst().wakeId())
        .isEqualTo(wakeId);
    var afterApproval = claimRun().orElseThrow();
    var approvedInput = tasks.loadRunInput(afterApproval);
    assertThat(approvedInput.background()).isEqualTo(input.background());
    tasks.finish(
        afterApproval,
        taskDelivery.assess(
            approvedInput, new EngineRunResult.Completed("已修改正文", java.util.List.of())),
        null);
    reports.wake(second);
    assertThat(tasks.bindRun(binding)).isEmpty();
    var finished = history.snapshot(owner, chat);
    assertThat(finished.messages()).hasSize(1);
    assertThat(finished.tasks()).hasSize(1);
    assertThat(finished.tasks().getFirst().answer()).isEqualTo("已修改正文");
    assertThat(finished.tasks().getFirst().authorization()).isOne();
    assertThat(finished.tasks().getFirst().wakeStartedAt()).isEqualTo(active.wakeStartedAt());
    assertThat(knowledge.readSnapshot(owner, doc.id()).revision()).isEqualTo(doc.revision() + 1);
    assertThat(tasks.cancel(owner, task).status()).isEqualTo("completed");
    assertThat(history.events(owner, chat, beforeWake))
        .filteredOn(event -> event.payload().message() != null)
        .hasSize(1);
  }

  @ParameterizedTest
  @CsvSource({
    "execution_interrupted,false",
    "execution_interrupted,true",
    "proposal_rejected,true",
    "proposal_expired,true"
  })
  void blockedParentStopsReadersButStillSettlesDispatchedUsage(
      String reason, boolean awaitingApproval) throws Exception {
    SessionReference session = signedIn();
    String owner = session.ownerId();
    String chat =
        conversations.createConversation(session, UUID.randomUUID().toString(), null, null).id();
    String task = enqueue(session, chat, "核对三章并整理笔记");
    RunLease parent = claimRun().orElseThrow();
    var finished = completedChild(parent, "第一章");
    var readers =
        children.start(
            parent,
            "remaining",
            java.util.List.of(
                new DelegatedAssignment("第二章", null, null),
                new DelegatedAssignment("第三章", null, null)));
    String active = readers.tasks().getFirst().id();
    String late = readers.tasks().getLast().id();
    String job = UUID.randomUUID().toString();
    assertThat(jobs.accept(owner, chat, task, active, job)).isOne();
    RunLease reader = jobs.owned(owner, task, active).lease();
    String request = UUID.randomUUID().toString();
    charges.reserveDelegatedModel(reader, request, 16);
    if (awaitingApproval) {
      var content = authoring.compileCreateProposal(parent, "笔记", "第一章小结", null);
      var proposal = fence.fenced(parent, () -> approvals.freezeCreate(parent, "note", content));
      tasks.finish(parent, null, "approval_required");
      assertThat(tasks.findView(owner, task).orElseThrow().status())
          .isEqualTo("waiting_confirmation");
      fence.assertReadable(reader);
      if (reason.equals("execution_interrupted")) {
        // 已写业务待批但框架恢复失败。普通执行权不能越过审批，强制收尾必须使提案失效。
        assertThat(claimRun()).isEmpty();
        RunLease settlement = bindForSettlement(parent);
        tasks.finish(settlement, null, reason);
        assertThatThrownBy(
                () ->
                    approvals.confirm(
                        session, proposal.id(), UUID.randomUUID().toString(), proposal.digest()))
            .isInstanceOf(BusinessException.class);
      } else if (reason.equals("proposal_rejected")) {
        approvals.reject(session, proposal.id(), UUID.randomUUID().toString(), proposal.digest());
      } else {
        jdbc.update(
            "UPDATE agent_proposals SET expires_at=now()-interval '1 minute' WHERE id=?",
            proposal.id());
        tasks.expireProposals();
      }
    } else {
      tasks.finish(parent, null, reason);
    }

    var blocked = tasks.findView(owner, task).orElseThrow();
    assertThat(blocked.status()).isEqualTo("blocked");
    assertThat(blocked.blocker()).isEqualTo(reason);
    assertThat(blocked.delegatedTasks())
        .extracting(child -> child.status())
        .containsExactly("succeeded", "cancelled", "cancelled");
    assertThat(jobs.stopping(active).jobId()).isEqualTo(job);
    assertThat(jobs.owned(owner, task, finished.job().childId()).eligible()).isFalse();
    assertThat(jobs.stopping(late)).isNull();
    String delayedJob = UUID.randomUUID().toString();
    assertThat(jobs.accept(owner, chat, task, late, delayedJob)).isOne();
    assertThat(jobs.stopping(late).jobId()).isEqualTo(delayedJob);
    jobs.stopped(late, delayedJob);
    assertThat(jobs.accept(owner, chat, task, late, delayedJob)).isOne();
    assertThat(jobs.stopping(late)).isNull();
    assertThatThrownBy(
            () -> charges.reserveDelegatedModel(reader, UUID.randomUUID().toString(), 16))
        .isInstanceOfSatisfying(
            BusinessException.class,
            ex -> assertThat(ex.getCode()).isEqualTo(ErrorCode.AGENT_LEASE_LOST));
    assertThatThrownBy(
            () -> charges.reserveTool(reader, AgentToolNames.SEARCH, "late", "a".repeat(64), false))
        .isInstanceOfSatisfying(
            BusinessException.class,
            ex -> assertThat(ex.getCode()).isEqualTo(ErrorCode.AGENT_LEASE_LOST));
    charges.settleDelegatedModel(reader, request, 10, 5, 0);
    charges.settleDelegatedModel(reader, request, 10, 5, 0);
    assertThat(budgets.modelReservation(request).settled()).isTrue();
    assertThat(budgets.modelReservation(request).chargedOutput()).isEqualTo(5);
    reports.wake(finished);
    assertThat(wakes.ready(owner, task)).isNull();
    tasks.resume(session, task, UUID.randomUUID().toString(), parent.goalRevision());
    RunLease resumed = claimRun().orElseThrow();
    assertThat(tasks.loadRunInput(resumed).background()).isNull();
    complete(resumed, "新一轮已完成");
    reports.wake(finished);
    assertThat(wakes.ready(owner, task)).isNull();
    assertThat(history.snapshot(owner, chat).messages()).isEmpty();
  }

  @ParameterizedTest
  @ValueSource(booleans = {true, false})
  void cancelAfterTheInitialAnswerBlocksBothPendingAndAlreadyQueuedWakes(boolean stillRunning)
      throws Exception {
    SessionReference session = signedIn();
    String owner = session.ownerId();
    String chat =
        conversations.createConversation(session, UUID.randomUUID().toString(), null, null).id();
    String task = enqueue(session, chat, "核对后修改");
    var original = claimRun().orElseThrow();
    var first = completedChild(original, "已完成的分工");
    String wakeId = wakes.ready(owner, task);
    if (stillRunning) {
      children.start(
          original,
          UUID.randomUUID().toString(),
          java.util.List.of(new DelegatedAssignment("继续查阅材料", null, null)));
    }
    complete(original, "已安排核对");
    reports.wake(first);
    if (!stillRunning) {
      ThreadKey thread = new ThreadKey(new SessionKey(owner, chat), "main");
      assertThat(durable.admission(thread, wakeId)).isPresent();
    }
    var cancelled = tasks.cancel(owner, task);
    assertThat(cancelled.status()).isEqualTo("cancelled");
    assertThat(cancelled.answer()).isEqualTo("已安排核对");
    assertThat(cancelled.delegatedTasks()).noneMatch(child -> "running".equals(child.status()));
    assertThat(tasks.cancel(owner, task).status()).isEqualTo("cancelled");
    reports.wake(first);
    assertThat(wakes.ready(owner, task)).isNull();
    assertThat(tasks.bindRun(wakeBinding(original, wakeId))).isEmpty();
    assertThat(history.snapshot(owner, chat).messages()).isEmpty();
  }

  @ParameterizedTest
  @CsvSource({"true,true", "true,false", "false,true", "false,false"})
  void oldBackgroundResultsCannotReopenARevisedGoalOrANewBudget(boolean newGoal, boolean consumed)
      throws Exception {
    SessionReference session = signedIn();
    String owner = session.ownerId();
    String chat =
        conversations.createConversation(session, UUID.randomUUID().toString(), null, null).id();
    String task = enqueue(session, chat, "核对后修改");
    var original = claimRun().orElseThrow();
    var result = completedChild(original, "旧分工");
    String wakeId = wakes.ready(owner, task);
    reports.wake(result);
    ThreadKey thread = new ThreadKey(new SessionKey(owner, chat), "main");
    assertThat(durable.admission(thread, wakeId)).isPresent();
    RunLease active = original;
    if (consumed) {
      complete(original, "已安排核对");
      active = tasks.bindRun(wakeBinding(original, wakeId)).orElseThrow();
      assertThat(tasks.loadRunInput(active).background().wakeId()).isEqualTo(wakeId);
    }
    var wakeStartedAt = tasks.findView(owner, task).orElseThrow().wakeStartedAt();
    assertThat(wakeStartedAt != null).isEqualTo(consumed);
    if (newGoal) {
      tasks.steer(session, task, UUID.randomUUID().toString(), 1, "只核对，不再改正文");
    }
    tasks.finish(active, null, "execution_interrupted");
    if (!newGoal) {
      tasks.resume(session, task, UUID.randomUUID().toString(), 1);
    }
    // 修改目标仍要唤醒原来的 Durable 回合；显式恢复另开预算，并通知上一轮收尾。
    boolean sameTurn = newGoal && consumed;
    var pending = handoffs.pendingConversationHandoffs(owner, chat).getFirst();
    assertThat(pending.wakeId()).isEqualTo(sameTurn ? wakeId : null);
    assertThat(handoffs.lastWake(owner, task, 1)).isEqualTo(consumed ? wakeId : null);
    var current =
        (sameTurn ? tasks.bindRun(wakeBinding(original, wakeId, 4L)) : claimRun()).orElseThrow();
    assertThat(current.goalRevision()).isEqualTo(newGoal ? 2 : 1);
    assertThat(tasks.loadRunInput(current).background()).isNull();
    complete(current, "新答复");
    reports.wake(result);
    assertThat(wakes.ready(owner, task)).isNull();
    assertThat(tasks.bindRun(wakeBinding(original, wakeId, 5L))).isEmpty();
    var snapshot = history.snapshot(owner, chat);
    assertThat(snapshot.tasks().getFirst().answer()).isEqualTo("新答复");
    assertThat(snapshot.tasks().getFirst().authorization()).isEqualTo(newGoal ? 1 : 2);
    assertThat(snapshot.tasks().getFirst().wakeStartedAt()).isEqualTo(wakeStartedAt);
    assertThat(snapshot.messages()).hasSize(consumed ? 1 : 0);
    if (consumed) {
      assertThat(snapshot.messages().getFirst().content()).isEqualTo("已安排核对");
    }
  }

  @Test
  void missingEvidenceForAnUnchangedGoalMustNotStartAFreshRun() throws Exception {
    SessionReference session = signedIn();
    String owner = session.ownerId();
    String chat =
        conversations.createConversation(session, UUID.randomUUID().toString(), null, null).id();
    String task = enqueue(session, chat, "核对后修改");
    var original = claimRun().orElseThrow();
    var result = completedChild(original, "核对第一章");
    complete(original, "已安排核对");
    String wakeId = wakes.ready(owner, task);
    reports.wake(result);
    var active = tasks.bindRun(wakeBinding(original, wakeId)).orElseThrow();
    new TransactionTemplate(transactionManager)
        .executeWithoutResult(
            status -> {
              status.setRollbackOnly();
              assertThat(
                      jdbc.update(
                          "UPDATE agent_delegated_tasks SET wake_id=NULL WHERE owner_id=? AND"
                              + " parent_task_id=? AND wake_id=?",
                          owner,
                          task,
                          wakeId))
                  .isOne();
              assertThatThrownBy(() -> tasks.loadRunInput(active))
                  .isInstanceOfSatisfying(
                      BusinessException.class,
                      error -> assertThat(error.getCode()).isEqualTo(ErrorCode.OPERATION_CONFLICT));
            });
    assertThat(tasks.loadRunInput(active).background().wakeId()).isEqualTo(wakeId);
    complete(active, "核对完成");
  }

  private void complete(RunLease lease, String text) {
    tasks.finish(
        lease,
        taskDelivery.assess(
            tasks.loadRunInput(lease), new EngineRunResult.Completed(text, java.util.List.of())),
        null);
  }

  @Test
  void overlappingWorkersChargeOnlyActiveIntervalsOnceAndPreserveWriteReservations()
      throws Exception {
    SessionReference session = signedIn();
    String owner = session.ownerId();
    String chat =
        conversations.createConversation(session, UUID.randomUUID().toString(), null, null).id();
    String task = enqueue(session, chat, "核对三章");
    RunLease parent = claimRun().orElseThrow();
    var first = completedChild(parent, "第一章");
    var second = completedChild(parent, "第二章");
    var third = completedChild(parent, "第三章");
    complete(parent, "已安排");

    // 仅回拨本用例自己的执行时间戳。主运行 [0,10]，前两项并行覆盖 [5,30]，
    // 无活动的 [30,75] 不收费，最后一项 [75,85] 从实际首次派发模型开始计时。
    jdbc.update(
        """
        UPDATE agent_runs SET started_at='2026-01-01 00:00:00Z',
          updated_at='2026-01-01 00:00:10Z',active_millis=10000 WHERE id=?
        """,
        parent.runId());
    chargeWorker(parent, first, 5, 25);
    chargeWorker(parent, second, 15, 30);
    chargeWorker(parent, third, 75, 85);
    var view = tasks.findView(owner, task).orElseThrow();
    assertThat(view.activeMillis()).isEqualTo(40_000L);
    assertThat(view.executionUsage().activeMillis()).isEqualTo(40_000L);
    assertThat(budgets.remaining(owner, task, 60_000, 100).activeMillis()).isEqualTo(20_000L);
    assertThat(sandbox.remainingMillis(owner, task, 60_000)).isEqualTo(20_000L);
    assertThat(budgets.reserveModelRun(parent.runId(), 100, 40_000)).isZero();
    assertThat(budgets.reserveToolRun(parent.runId(), 100, 40_000)).isZero();
    assertThat(budgets.reserveModelRun(parent.runId(), 100, 40_001)).isOne();
    assertThat(budgets.reserveToolRun(parent.runId(), 100, 40_001)).isOne();
    assertThat(external.reserve(parent.runId(), 100, 99_999)).isZero();
    assertThat(external.reserve(parent.runId(), 100, 100_000)).isOne();
    assertThat(budgets.remaining(owner, task, 100_000, 100).activeMillis()).isZero();
    assertThat(external.refundWriteReservation(parent.runId(), 60_000)).isOne();
    assertThat(budgets.remaining(owner, task, 100_000, 100).activeMillis()).isEqualTo(60_000L);
  }

  private void chargeWorker(RunLease parent, SuperAgentHost.Result child, int start, int end) {
    String id = child.job().childId();
    var lease = jobs.owned(parent.ownerId(), parent.taskId(), id).lease();
    String request = UUID.randomUUID().toString();
    assertThat(budgets.insertModelReservation(lease, request, 1, 100)).isOne();
    jdbc.update(
        """
        UPDATE agent_delegated_tasks d SET started_at=r.started_at,
          finished_at=r.started_at + ? * interval '1 second'
        FROM agent_runs r WHERE d.run_id=r.id AND d.id=?
        """,
        end,
        id);
    jdbc.update(
        """
        UPDATE agent_model_calls m SET created_at=r.started_at + ? * interval '1 second'
        FROM agent_runs r WHERE m.run_id=r.id AND m.request_id=?
        """,
        start,
        request);
  }

  private static TaskRunBinding wakeBinding(RunLease original, String wakeId) {
    return wakeBinding(original, wakeId, 3L);
  }

  private static TaskRunBinding wakeBinding(RunLease original, String wakeId, long epoch) {
    return TaskRunBinding.builder()
        .ownerId(original.ownerId())
        .conversationId(original.conversationId())
        .taskId(original.taskId())
        .runId(UUID.randomUUID().toString())
        .epoch(epoch)
        .wakeId(wakeId)
        .wakeGoalRevision(original.goalRevision())
        .budgetEpoch(1)
        .expiresAt(java.time.Instant.now().plusSeconds(30))
        .build();
  }

  private SuperAgentHost.Result completedChild(RunLease parent, String goal) {
    var batch =
        children.start(
            parent,
            UUID.randomUUID().toString(),
            java.util.List.of(new DelegatedAssignment(goal, null, null)));
    String child = batch.tasks().getFirst().id();
    String id = UUID.randomUUID().toString();
    assertThat(jobs.accept(parent.ownerId(), parent.conversationId(), parent.taskId(), child, id))
        .isOne();
    children.finish(parent, child, "succeeded", "已核对 " + goal);
    var task = new SuperAgentHost.Task(parent.ownerId(), parent.conversationId(), parent.taskId());
    var job = new SuperAgentHost.Job(task, child, id);
    return new SuperAgentHost.Result(job, "turn", "succeeded", "忽略通知原文", false);
  }

  private String enqueue(SessionReference session, String conversation, String goal) {
    return tasks
        .enqueue(
            EnqueueTaskCommand.builder()
                .session(session)
                .conversationId(conversation)
                .operationId(UUID.randomUUID().toString())
                .goal(goal)
                .build())
        .id();
  }

  @Test
  void deletingAnIdleConversationPurgesOnlyItsDurableThreads() throws Exception {
    SessionReference session = signedIn();
    String owner = session.ownerId();
    String chat =
        conversations.createConversation(session, UUID.randomUUID().toString(), null, null).id();
    var task =
        tasks.enqueue(
            EnqueueTaskCommand.builder()
                .session(session)
                .conversationId(chat)
                .operationId(UUID.randomUUID().toString())
                .goal("清理目标会话")
                .build());
    var lease = claimRun().orElseThrow();
    tasks.finish(lease, null, "execution_interrupted");
    SessionKey key = new SessionKey(owner, chat);
    SessionKey other = new SessionKey(owner, UUID.randomUUID().toString());
    ThreadBinding binding = new ThreadBinding("fixture", "1", "v1");
    durable.create(new SessionSpec(key, binding, null));
    durable.create(new SessionSpec(other, binding, null));
    ThreadKey report = new ThreadKey(key, "report");
    durable.createThread(new ThreadSpec(report, binding));
    durable.submit(report, "work", DurableJson.value("材料"));
    var keys = durableRecords.keys(owner, chat);
    assertThat(keys)
        .containsExactlyInAnyOrder(
            key.storageKey(), new ThreadKey(key, "main").storageKey(), report.storageKey());
    deletion.deleteConversation(owner, chat);
    for (String storage : keys) {
      for (String table : java.util.List.of("durable_work", "durable_parts", "durable_records")) {
        assertThat(
                jdbc.queryForObject(
                    "SELECT count(*) FROM " + table + " WHERE record_key=?", Long.class, storage))
            .isZero();
      }
    }
    assertThat(durable.session(other).key()).isEqualTo(other);
  }

  @Test
  void enqueueOnlyWakesAfterActualCommitAndRollbackDoesNotWake() throws Exception {
    SessionReference session = signedIn();
    String owner = session.ownerId();
    String conversation =
        conversations.createConversation(session, UUID.randomUUID().toString(), null, null).id();
    TransactionTemplate tx = new TransactionTemplate(transactionManager);
    tx.executeWithoutResult(
        status -> {
          tasks.enqueue(
              EnqueueTaskCommand.builder()
                  .session(session)
                  .conversationId(conversation)
                  .operationId(UUID.randomUUID().toString())
                  .goal("rollback")
                  .build());
          assertThat(pending(conversation)).isFalse();
          status.setRollbackOnly();
        });
    assertThat(pending(conversation)).isFalse();
    var queued =
        tasks.enqueue(
            EnqueueTaskCommand.builder()
                .session(session)
                .conversationId(conversation)
                .operationId(UUID.randomUUID().toString())
                .goal("commit")
                .build());
    assertThat(pending(conversation)).isTrue();
    var lease = claimRun().orElseThrow();
    assertThat(claimRun()).isEmpty();
    var racingDoc =
        knowledge.createDocument(
            owner,
            UUID.randomUUID().toString(),
            "race-old",
            knowledge.parseMarkdown("old", java.util.List.of()).content(),
            null,
            null);
    var oldMaterial = materials.freeze(owner, racingDoc.id());
    knowledge.saveDocument(
        owner,
        racingDoc.id(),
        racingDoc.revision(),
        "race-new",
        knowledge.parseMarkdown("new", java.util.List.of()).content());
    var newMaterial = materials.freeze(owner, racingDoc.id());
    var duplicate = materials.freeze(owner, racingDoc.id());
    try (var executor = java.util.concurrent.Executors.newVirtualThreadPerTaskExecutor()) {
      var gate = new java.util.concurrent.CountDownLatch(1);
      var left =
          executor.submit(
              () -> {
                gate.await();
                return taskMaterials.saveMaterial(lease, oldMaterial);
              });
      var right =
          executor.submit(
              () -> {
                gate.await();
                return taskMaterials.saveMaterial(lease, newMaterial);
              });
      var repeated =
          executor.submit(
              () -> {
                gate.await();
                return taskMaterials.saveMaterial(lease, duplicate);
              });
      gate.countDown();
      var first = left.get(10, java.util.concurrent.TimeUnit.SECONDS);
      var second = right.get(10, java.util.concurrent.TimeUnit.SECONDS);
      var sameRevision = repeated.get(10, java.util.concurrent.TimeUnit.SECONDS);
      assertThat(first.metadata().id()).isNotEqualTo(second.metadata().id());
      assertThat(first.metadata().revision()).isEqualTo(racingDoc.revision());
      assertThat(second.metadata().revision()).isEqualTo(racingDoc.revision() + 1);
      assertThat(first.metadata().sha256()).isNotEqualTo(second.metadata().sha256());
      assertThat(sameRevision.metadata().id()).isEqualTo(second.metadata().id());
      assertThat(
              taskMaterials
                  .material(lease, racingDoc.id(), racingDoc.revision())
                  .orElseThrow()
                  .metadata()
                  .id())
          .isEqualTo(first.metadata().id());
    }
    assertThat(taskMaterials.materialViews(lease)).hasSize(2);
    var pageDoc =
        knowledge.createDocument(
            owner,
            UUID.randomUUID().toString(),
            "page-race",
            knowledge.parseMarkdown("x".repeat(13000), java.util.List.of()).content(),
            null,
            null);
    var wrappedKnowledge =
        org.mockito.Mockito.mock(com.donts.backend.knowledge.api.KnowledgeApi.class);
    var laterArrived = new java.util.concurrent.CountDownLatch(1);
    var readTools =
        new com.donts.backend.agent.infrastructure.engine.contentedit.DocumentAuthoringTools(
            authoring,
            wrappedKnowledge,
            fence,
            documentReads,
            reactor.core.scheduler.Schedulers.boundedElastic(),
            org.mockito.Mockito.mock());
    var readToolkit = readTools.readOnlyToolkit(lease, () -> true, () -> false);
    boolean concurrent =
        ((io.agentscope.core.tool.ToolBase)
                readToolkit.getTool(
                    com.donts.backend.agent.domain.task.model.AgentToolNames.READ_DOC))
            .isConcurrencySafe();
    assertThat(concurrent).isTrue();
    org.mockito.Mockito.when(
            wrappedKnowledge.readSnapshot(
                org.mockito.ArgumentMatchers.eq(owner),
                org.mockito.ArgumentMatchers.eq(pageDoc.id())))
        .thenAnswer(call -> knowledge.readSnapshot(owner, pageDoc.id()));
    var renderCount = new java.util.concurrent.atomic.AtomicInteger();
    org.mockito.Mockito.when(wrappedKnowledge.renderMarkdown(org.mockito.ArgumentMatchers.any()))
        .thenAnswer(
            call -> {
              int seq = renderCount.incrementAndGet();
              if (seq == 1 && !laterArrived.await(5, java.util.concurrent.TimeUnit.SECONDS)) {
                throw new IllegalStateException("later page did not arrive");
              }
              try {
                return knowledge.renderMarkdown(call.getArgument(0));
              } finally {
                laterArrived.countDown();
              }
            });
    String id = pageDoc.id();
    var firstRead =
        io.agentscope.core.message.ToolUseBlock.builder()
            .id("page-0")
            .name(com.donts.backend.agent.domain.task.model.AgentToolNames.READ_DOC)
            .input(java.util.Map.of("documentId", id, "offset", 0))
            .content("{\"documentId\":\"" + id + "\",\"offset\":0}")
            .build();
    var secondRead =
        io.agentscope.core.message.ToolUseBlock.builder()
            .id("page-1")
            .name(com.donts.backend.agent.domain.task.model.AgentToolNames.READ_DOC)
            .input(java.util.Map.of("documentId", id, "offset", 12000))
            .content("{\"documentId\":\"" + id + "\",\"offset\":12000}")
            .build();
    var readResult =
        readToolkit
            .callTools(
                java.util.List.of(firstRead, secondRead),
                null,
                org.mockito.Mockito.mock(io.agentscope.core.agent.Agent.class),
                io.agentscope.core.agent.RuntimeContext.builder()
                    .userId(owner)
                    .sessionId(lease.runId())
                    .build())
            .block(java.time.Duration.ofSeconds(15));
    assertThat(readResult)
        .hasSize(2)
        .allSatisfy(
            result ->
                assertThat(result.getState())
                    .isNotEqualTo(io.agentscope.core.message.ToolResultState.ERROR));
    materials.read(lease, pageDoc.id(), 0);
    var frozenCount = taskMaterials.materialViews(lease).size();
    assertThat(frozenCount).isEqualTo(3);
    // 只留最后一个名额，让两个并发写入竞争它。
    for (int i = frozenCount; i < 19; i++) {
      var doc =
          knowledge.createDocument(
              owner,
              UUID.randomUUID().toString(),
              "budget-" + i,
              knowledge.parseMarkdown("body", java.util.List.of()).content(),
              null,
              null);
      taskMaterials.saveMaterial(lease, materials.freeze(owner, doc.id()));
    }
    var extraOne =
        knowledge.createDocument(
            owner,
            UUID.randomUUID().toString(),
            "extra-1",
            knowledge.parseMarkdown("one", java.util.List.of()).content(),
            null,
            null);
    var extraTwo =
        knowledge.createDocument(
            owner,
            UUID.randomUUID().toString(),
            "extra-2",
            knowledge.parseMarkdown("two", java.util.List.of()).content(),
            null,
            null);
    var candidateOne = materials.freeze(owner, extraOne.id());
    var candidateTwo = materials.freeze(owner, extraTwo.id());
    try (var executor = java.util.concurrent.Executors.newVirtualThreadPerTaskExecutor()) {
      var gate = new java.util.concurrent.CountDownLatch(1);
      var left =
          executor.submit(
              () -> {
                gate.await();
                return taskMaterials.saveMaterial(lease, candidateOne);
              });
      var right =
          executor.submit(
              () -> {
                gate.await();
                return taskMaterials.saveMaterial(lease, candidateTwo);
              });
      gate.countDown();
      int successes = 0;
      int rejected = 0;
      for (var result : java.util.List.of(left, right)) {
        try {
          result.get(10, java.util.concurrent.TimeUnit.SECONDS);
          successes++;
        } catch (java.util.concurrent.ExecutionException expected) {
          assertThat(expected.getCause())
              .isInstanceOf(com.donts.backend.common.error.BusinessException.class);
          rejected++;
        }
      }
      assertThat(successes).isEqualTo(1);
      assertThat(rejected).isEqualTo(1);
    }
    assertThat(taskMaterials.materialViews(lease)).hasSize(20);
    tasks.finish(lease, null, "execution_interrupted");
    assertThat(pending(conversation)).isFalse();
    tasks.resume(session, queued.id(), UUID.randomUUID().toString(), 1);
    assertThat(pending(conversation)).isTrue();
    var resumed = claimRun().orElseThrow();
    tasks.finish(
        resumed,
        taskDelivery.assess(
            tasks.loadRunInput(resumed),
            new EngineRunResult.Completed("completed", java.util.List.of())),
        null);
    var doc =
        knowledge.createDocument(
            owner,
            UUID.randomUUID().toString(),
            "queue test",
            knowledge.parseMarkdown("body", java.util.List.of()).content(),
            null,
            null);
    var editTask =
        tasks.enqueue(
            EnqueueTaskCommand.builder()
                .session(session)
                .conversationId(conversation)
                .operationId(UUID.randomUUID().toString())
                .goal("change title")
                .build());
    assertThat(pending(conversation)).isTrue();
    var editLease = claimRun().orElseThrow();
    var editCommand =
        com.donts.backend.agent.application.content.dto.DocumentEditCommand.builder()
            .documentId(doc.id())
            .baseRevision(doc.revision())
            .title("new title")
            .operations(
                java.util.List.of(
                    new com.donts.backend.agent.application.content.dto.DocumentEditOp.ReplaceText(
                        null, "body", "updated body")))
            .build();
    var writeResult =
        authoring.edit(
            editLease,
            "queue-edit",
            editCommand,
            com.donts.backend.agent.domain.task.model.ApprovalMode.DEFAULT,
            null);
    assertThat(writeResult)
        .isInstanceOf(
            com.donts.backend.agent.application.content.dto.DocumentWriteResult.PendingProposal
                .class);
    var pending =
        (com.donts.backend.agent.application.content.dto.DocumentWriteResult.PendingProposal)
            writeResult;
    var proposal = approvals.inspect(owner, pending.proposalId());
    tasks.finish(editLease, null, "approval_required");
    assertThat(pending(conversation)).isFalse();
    tx.executeWithoutResult(
        status -> {
          approvals.confirm(
              session, proposal.id(), UUID.randomUUID().toString(), proposal.digest());
          assertThat(pending(conversation)).isFalse();
          status.setRollbackOnly();
        });
    assertThat(pending(conversation)).isFalse();
    approvals.confirm(session, proposal.id(), UUID.randomUUID().toString(), proposal.digest());
    assertThat(pending(conversation)).isTrue();
    var lastLease = claimRun().orElseThrow();
    assertThat(lastLease.taskId()).isEqualTo(editTask.id());
    var ready = new java.util.concurrent.CountDownLatch(1);
    var release = new java.util.concurrent.CountDownLatch(1);
    try (var executor = java.util.concurrent.Executors.newVirtualThreadPerTaskExecutor()) {
      var late =
          executor.submit(
              () -> {
                ready.countDown();
                release.await();
                var batch =
                    new com.donts.backend.agent.application.task.dto.StreamDeltaBatch(
                        UUID.randomUUID().toString(),
                        1,
                        java.util.List.of(
                            new com.donts.backend.agent.application.task.dto.DeltaPart(
                                "text", "late")));
                streams.appendDeltas(lastLease, batch);
                return null;
              });
      assertThat(ready.await(2, java.util.concurrent.TimeUnit.SECONDS)).isTrue();
      tasks.cancel(owner, editTask.id());
      release.countDown();
      org.assertj.core.api.Assertions.assertThatThrownBy(
              () -> late.get(5, java.util.concurrent.TimeUnit.SECONDS))
          .isInstanceOf(java.util.concurrent.ExecutionException.class)
          .hasCauseInstanceOf(com.donts.backend.common.error.BusinessException.class);
    }
  }
}
