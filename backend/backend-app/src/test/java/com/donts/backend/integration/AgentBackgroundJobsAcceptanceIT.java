package com.donts.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.awaitility.Awaitility.await;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.mockingDetails;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.conversation.ConversationCoordinator;
import com.donts.backend.agent.application.execution.TaskDelivery;
import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.model.ModelProfiles;
import com.donts.backend.agent.application.model.ModelProviders;
import com.donts.backend.agent.application.task.DelegatedTaskService;
import com.donts.backend.agent.application.task.TaskCoordinator;
import com.donts.backend.agent.application.task.dto.DelegatedAssignment;
import com.donts.backend.agent.application.task.dto.EnqueueTaskCommand;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.DelegatedTaskStore;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.delegation.cloud.CloudBackgroundHandoff;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelFactory;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentJobs;
import com.donts.backend.agent.infrastructure.persistence.task.BackgroundJobMapper;
import com.donts.backend.agent.infrastructure.persistence.task.TaskWake;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.IdentityApi;
import io.agentscope.core.message.ContentBlock;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.GenerateOptions;
import io.agentscope.core.model.Model;
import io.agentscope.core.model.ToolSchema;
import io.agentscope.durable.DurableRuntime;
import io.agentscope.durable.DurableTypes.SessionKey;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.dao.TransientDataAccessResourceException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.annotation.DirtiesContext;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.context.bean.override.mockito.MockitoSpyBean;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Sinks;

/** 专用 PostgreSQL 和 Redis。只有模型网络响应使用本地替身，执行、只读工具、计量和汇报走生产实现。 */
@SpringBootTest(
    webEnvironment = SpringBootTest.WebEnvironment.NONE,
    properties = {"backend.agent.worker-enabled=false", "backend.asset.enabled=false"})
@DirtiesContext
class AgentBackgroundJobsAcceptanceIT extends ManualTaskRuns {
  @Autowired IdentityApi identity;
  @Autowired com.donts.backend.knowledge.api.KnowledgeApi knowledge;
  @Autowired ModelProviders providers;
  @Autowired ModelProfiles profiles;
  @Autowired ConversationCoordinator conversations;
  @Autowired TaskCoordinator tasks;
  @Autowired TaskDelivery delivery;
  @Autowired DelegatedTaskStore children;
  @Autowired DelegatedTaskService commands;
  @MockitoSpyBean BackgroundJobMapper bindings;
  @MockitoSpyBean TaskWake wakeups;
  @Autowired CloudBackgroundHandoff handoff;
  @Autowired SuperAgentHost host;
  @Autowired SuperAgentJobs jobs;
  @Autowired DurableRuntime runtime;
  @Autowired TaskFence fence;
  @Autowired TaskBudgetStore budgets;
  @Autowired JdbcTemplate jdbc;
  @MockitoBean AgentModelFactory models;

  @DynamicPropertySource
  static void environment(DynamicPropertyRegistry registry) {
    AgentPersistenceAcceptanceIT.environment(registry);
  }

  @Test
  void acceptedWorkOutlivesParentAndSteersTheOriginalReaderThenWakesExactlyOnce() throws Exception {
    String owner =
        identity
            .initialize(
                "reader-" + UUID.randomUUID().toString().substring(0, 10) + "@example.test",
                "isolated-contract-password-2026")
            .id();
    var session = AgentPersistenceAcceptanceIT.activeSession(owner);
    PersonalModelFixture.select(providers, profiles, owner);
    var article =
        knowledge.createDocument(
            owner,
            uuid(),
            "核对背景资料",
            knowledge.parseMarkdown("专用验收编号 NP-7389", List.of()).content(),
            null,
            null);
    String conversation = conversations.createConversation(session, uuid(), null, null).id();
    var submitted =
        tasks.enqueue(
            EnqueueTaskCommand.builder()
                .session(session)
                .conversationId(conversation)
                .operationId(uuid())
                .goal("后台核验原文后向我汇报")
                .build());
    // 停止前的一笔预留、三次读模型、一次主答恰好用完。后台唤醒不得开启新的预算周期。
    jdbc.update(
        "UPDATE agent_tasks SET attributes=jsonb_set(attributes,'{executionPolicies,1,limits,modelRequests}','5') WHERE id=?",
        submitted.id());
    RunLease parent = claimRun().orElseThrow();
    assertThat(parent.taskId()).isEqualTo(submitted.id());
    runtime.createSession(new SessionKey(owner, conversation), "donts-cloud");

    // 模拟业务交接已提交、进程尚未来得及发出框架命令。父运行正常完成，旧执行不能写主流。
    var batch =
        children.start(
            parent,
            "verify",
            List.of(
                new DelegatedAssignment("核对背景资料", null, null),
                new DelegatedAssignment("应该被停止", null, null)));
    String first = batch.tasks().getFirst().id();
    String second = batch.tasks().getLast().id();
    var assessment =
        delivery.assess(
            tasks.loadRunInput(parent), new EngineRunResult.Completed("已交给后台", List.of()));
    tasks.finish(parent, assessment, null);
    // 该人为构造的未交接父运行没有消耗框架租约，首个真实主回合从 epoch 1 开始。
    jdbc.update(
        "UPDATE agent_tasks SET durable_epoch=0 WHERE id=? AND status='completed'",
        parent.taskId());
    RunLease reader = bindings.owned(owner, parent.taskId(), first).lease();
    fence.assertReadable(reader);
    assertThatThrownBy(() -> fence.assertActive(reader)).isInstanceOf(BusinessException.class);
    assertThatThrownBy(() -> fence.assertReadable(reader.toBuilder().ownerId(uuid()).build()))
        .isInstanceOf(BusinessException.class);
    assertThatThrownBy(
            () ->
                budgets.reserveTool(
                    reader, AgentToolNames.WRITE_DOC, "write", "a".repeat(64), false, false))
        .isInstanceOf(BusinessException.class);

    // 在官方 Job 尚未注册时点击单停。已发出的请求只允许在原分工上补结算一次。
    RunLease stopped = bindings.owned(owner, parent.taskId(), second).lease();
    String receipt = uuid();
    budgets.reserveDelegatedModel(stopped, receipt, 16);
    assertThatThrownBy(() -> budgets.reserveDelegatedModel(reader, receipt, 16))
        .isInstanceOfSatisfying(
            BusinessException.class,
            failure -> assertThat(failure.getCode()).isEqualTo(ErrorCode.OPERATION_CONFLICT));
    assertThat(commands.cancel(owner, parent.taskId(), second).status()).isEqualTo("cancelled");
    assertThatThrownBy(() -> fence.assertReadable(stopped)).isInstanceOf(BusinessException.class);
    assertThatThrownBy(() -> budgets.settleDelegatedModel(reader, receipt, 10, 5, 0))
        .isInstanceOf(BusinessException.class);
    budgets.settleDelegatedModel(stopped, receipt, 10, 5, 0);
    budgets.settleDelegatedModel(stopped, receipt, 10, 5, 0);
    assertThatThrownBy(() -> budgets.settleDelegatedModel(reader, receipt, 10, 5, 0))
        .isInstanceOfSatisfying(
            BusinessException.class,
            failure -> assertThat(failure.getCode()).isEqualTo(ErrorCode.OPERATION_CONFLICT));

    // 先让 MyBatis 写入真实 Job 身份，再丢失首次回执。框架重领时必须复用该身份。
    AtomicInteger admitted = new AtomicInteger();
    var accept = mockingDetails(bindings).getMockCreationSettings().getDefaultAnswer();
    doAnswer(
            invocation -> {
              Object applied = accept.answer(invocation);
              if (admitted.incrementAndGet() == 1) {
                throw new TransientDataAccessResourceException("Lost acknowledgement");
              }
              return applied;
            })
        .when(bindings)
        .accept(eq(owner), eq(conversation), eq(parent.taskId()), eq(first), anyString());
    // 子任务已落库、尚未向原主线程提交时，再模拟一次数据库短暂不可用。
    AtomicInteger notifications = new AtomicInteger();
    doAnswer(
            invocation -> {
              Object ready = invocation.callRealMethod();
              if (ready != null && notifications.incrementAndGet() == 1) {
                throw new TransientDataAccessResourceException("Wake temporarily unavailable");
              }
              return ready;
            })
        .when(wakeups)
        .ready(owner, parent.taskId());
    var model = new ReaderModel(article.id());
    when(models.createBound(any(), any())).thenReturn(model);
    handoff.flush();
    handoff.flush();
    runtime.start();
    try {
      assertThat(model.started.await(24, TimeUnit.SECONDS))
          .as("reader reached its model, accepted %s", admitted)
          .isTrue();
      String operation = uuid();
      for (int i = 0; i < 2; i++) {
        assertThat(commands.steer(owner, parent.taskId(), first, operation, "核对修订号").id())
            .isEqualTo(first);
      }
      model.ready.tryEmitEmpty();
      await()
          .atMost(Duration.ofSeconds(26))
          .untilAsserted(() -> assertThat(reports(conversation)).isEqualTo(1));
      var detail = commands.detail(owner, parent.taskId(), first, 0);
      assertThat(detail.task().status()).isEqualTo("succeeded");
      assertThat(detail.task().toolCallCount()).isEqualTo(2);
      assertThat(detail.task().iterationCount()).isEqualTo(3);
      assertThat(detail.task().summary()).isEqualTo("已按补充指令核实");
      assertThat(detail.steps()).anyMatch(step -> "completed".equals(step.status()));
      assertThat(commands.detail(owner, parent.taskId(), second, 0).task().status())
          .isEqualTo("cancelled");
      assertThat(commands.steer(owner, parent.taskId(), first, operation, "核对修订号").status())
          .isEqualTo("succeeded");
      assertThatThrownBy(() -> commands.steer(owner, parent.taskId(), first, uuid(), "迟到"))
          .isInstanceOfSatisfying(
              BusinessException.class,
              ex -> assertThat(ex.getCode()).isEqualTo(ErrorCode.OPERATION_CONFLICT));
      assertThat(notifications.get()).isGreaterThanOrEqualTo(2);
      var source = new SuperAgentHost.Task(owner, conversation, parent.taskId());
      String jobId = bindings.owned(owner, parent.taskId(), first).jobId();
      var done = jobs.get(new SuperAgentHost.Job(source, first, jobId));
      host.wake(done);
      assertThat(runtime.drain(Duration.ofSeconds(8))).isTrue();
      assertThat(reports(conversation)).isEqualTo(1);
      assertThat(model.calls).hasValue(4);
      assertThat(
              jdbc.queryForObject(
                  "SELECT sum(model_requests) FROM agent_runs WHERE task_id=? AND budget_epoch=1",
                  Integer.class,
                  parent.taskId()))
          .isEqualTo(5);
      assertThat(
              jdbc.queryForObject(
                  "SELECT budget_epoch FROM agent_tasks WHERE id=?",
                  Integer.class,
                  parent.taskId()))
          .isOne();
      assertThat(admitted).hasValue(2);
    } finally {
      model.ready.tryEmitEmpty();
      runtime.close();
    }
  }

  private int reports(String conversation) {
    return jdbc.queryForObject(
        """
        SELECT COUNT(*) FROM agent_conversation_messages m
        JOIN agent_tasks t ON t.id=m.linked_task_id AND t.conversation_id=m.conversation_id
        WHERE m.conversation_id=? AND m.role='assistant' AND m.kind='background_reply'
            AND m.content='已交给后台' AND t.status='completed' AND t.answer='后台核实汇报'
            AND t.wake_started_at IS NOT NULL
        """,
        Integer.class,
        conversation);
  }

  private static String uuid() {
    return UUID.randomUUID().toString();
  }

  private static final class ReaderModel implements Model {
    private final CountDownLatch started = new CountDownLatch(1);
    private final Sinks.One<Void> ready = Sinks.one();
    private final AtomicInteger calls = new AtomicInteger();
    private final String document;

    private ReaderModel(String document) {
      this.document = document;
    }

    @Override
    public String getModelName() {
      return "synthetic";
    }

    @Override
    public Flux<ChatResponse> stream(
        List<Msg> messages, List<ToolSchema> tools, GenerateOptions options) {
      calls.incrementAndGet();
      if (tools.stream().anyMatch(tool -> "delegate_tasks".equals(tool.getName()))) {
        assertThat(messages.stream().map(Msg::getTextContent).toList())
            .anyMatch(text -> text != null && text.contains("已按补充指令核实"));
        return emit(TextBlock.builder().text("后台核实汇报").build());
      }
      assertThat(tools)
          .extracting(ToolSchema::getName)
          .contains("search")
          .isSubsetOf("read_doc", "read_ref", "search");
      assertThat(messages)
          .noneMatch(
              message ->
                  message.getTextContent() != null && message.getTextContent().contains("应该被停止"));
      var outputs =
          messages.stream()
              .flatMap(m -> m.getContentBlocks(ToolResultBlock.class).stream())
              .flatMap(block -> block.getOutput().stream())
              .filter(TextBlock.class::isInstance)
              .map(TextBlock.class::cast)
              .map(TextBlock::getText)
              .toList();
      if (outputs.size() == 1) {
        assertThat(outputs.getFirst()).contains("核对背景资料");
        return emit(
            new ToolUseBlock(
                "read-document", "read_doc", Map.of("documentId", document, "mode", "markdown")));
      }
      if (!outputs.isEmpty()) {
        assertThat(outputs.getLast()).contains("NP-7389");
        assertThat(messages.stream().map(Msg::getTextContent).toList()).containsOnlyOnce("核对修订号");
        return emit(TextBlock.builder().text("已按补充指令核实").build());
      }
      started.countDown();
      ToolUseBlock call = new ToolUseBlock("read-once", "search", Map.of("query", "核对背景资料"));
      return ready.asMono().thenMany(emit(call));
    }

    private static Flux<ChatResponse> emit(ContentBlock block) {
      return Flux.just(ChatResponse.builder().content(List.of(block)).build());
    }
  }
}
