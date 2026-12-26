package com.donts.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;

import com.donts.backend.agent.application.conversation.ConversationCoordinator;
import com.donts.backend.agent.application.conversation.port.ConversationDeletionStore;
import com.donts.backend.agent.application.execution.TaskDelivery;
import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.material.port.TaskMaterialStore;
import com.donts.backend.agent.application.task.TaskCoordinator;
import com.donts.backend.agent.application.task.dto.EnqueueTaskCommand;
import com.donts.backend.agent.application.task.port.TaskStreamStore;
import com.donts.backend.agent.infrastructure.engine.durable.BackgroundCompletionDelivery;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost;
import com.donts.backend.agent.infrastructure.persistence.checkpoint.DurableSessionRecords;
import com.donts.backend.agent.infrastructure.persistence.task.TaskMapper;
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
  com.donts.backend.agent.application.model.ModelProviders modelProviders;

  @Autowired TaskCoordinator tasks;
  @Autowired ConversationCoordinator conversations;
  @Autowired TaskMaterialStore taskMaterials;
  @Autowired TaskStreamStore streams;
  @Autowired TaskDelivery taskDelivery;
  @Autowired com.donts.backend.agent.application.model.ModelProfiles modelProfiles;
  @Autowired IdentityApi identity;
  @Autowired com.donts.backend.knowledge.api.KnowledgeApi knowledge;
  @Autowired com.donts.backend.agent.application.approval.ApprovalService approvals;
  @Autowired com.donts.backend.agent.application.content.DocumentAuthoringService authoring;
  @Autowired com.donts.backend.agent.application.task.port.TaskFence fence;

  @Autowired
  com.donts.backend.agent.application.conversation.ConversationDocumentReads documentReads;

  @Autowired com.donts.backend.agent.application.material.KnowledgeMaterials materials;
  @Autowired TaskMapper handoffs;
  @Autowired BackgroundCompletionDelivery reports;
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
    var source = new SuperAgentHost.Task(owner, chat, parent);
    var job = new SuperAgentHost.Job(source, "job-child", "job");
    var result = new SuperAgentHost.Result(job, "turn", "succeeded", "核对完毕", false);
    reports.wake(result);
    reports.wake(result);
    ThreadKey thread = new ThreadKey(new SessionKey(owner, chat), "main");
    assertThat(pending(chat)).isFalse();
    assertThat(durable.admission(thread, result.wakeId())).isPresent();
    String accepted = durable.admission(thread, next + ":1").orElseThrow().turnId();
    var first = durable.claim(thread, "first", java.time.Duration.ofSeconds(10)).orElseThrow();
    assertThat(first.turnId()).isEqualTo(accepted);
    tasks.cancel(owner, next);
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
  void deletingAnIdleConversationPurgesOnlyItsDurableThreadsAndLegacyState() throws Exception {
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
    String slot = owner + ":" + task.id() + ":goal:2";
    jdbc.update(
        "INSERT INTO agent_scope_session_state(session_id,state_key,state_data) VALUES(?,'agent_state','{}')",
        slot);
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
    assertThat(handoffs.legacyCheckpoint(slot)).isNull();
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
            reactor.core.scheduler.Schedulers.boundedElastic());
    var readToolkit = readTools.readOnlyToolkit(lease, () -> true);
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
