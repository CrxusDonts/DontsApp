package com.donts.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.awaitility.Awaitility.await;
import static org.mockito.AdditionalAnswers.delegatesTo;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.doReturn;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.approval.ApprovalService;
import com.donts.backend.agent.application.conversation.cloud.ConversationCompactionService;
import com.donts.backend.agent.application.conversation.cloud.ConversationCoordinator;
import com.donts.backend.agent.application.conversation.cloud.ConversationMessageService;
import com.donts.backend.agent.application.conversation.cloud.dto.CompactConversationCommand;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationMessageAction;
import com.donts.backend.agent.application.conversation.cloud.dto.PostMessageCommand;
import com.donts.backend.agent.application.conversation.cloud.port.ConversationStore;
import com.donts.backend.agent.application.model.cloud.ModelProfiles;
import com.donts.backend.agent.application.model.cloud.ModelProviders;
import com.donts.backend.agent.application.task.cloud.TaskCoordinator;
import com.donts.backend.agent.application.task.cloud.dto.TaskView;
import com.donts.backend.agent.infrastructure.engine.durable.cloud.CloudTaskAdapter;
import com.donts.backend.agent.infrastructure.engine.durable.cloud.CloudTaskHandoff;
import com.donts.backend.agent.infrastructure.engine.model.provider.AgentModelFactory;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentJobs;
import com.donts.backend.agent.infrastructure.persistence.task.TaskMapper;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.ExecutionIdentity;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import com.donts.backend.identity.api.IdentityApi;
import com.donts.testing.agent.ContractModel;
import com.donts.testing.agent.ConversationContract;
import io.agentscope.durable.DurableRuntime;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.SessionBackend;
import io.agentscope.extensions.durable.jdbc.PostgresBackend;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import javax.sql.DataSource;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.annotation.DirtiesContext;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.context.bean.override.mockito.MockitoSpyBean;

@SpringBootTest(
    webEnvironment = SpringBootTest.WebEnvironment.NONE,
    properties = {"backend.agent.worker-enabled=false", "backend.asset.enabled=false"})
@DirtiesContext
class AgentConversationContractAcceptanceIT implements ConversationContract {
  @Autowired IdentityApi accounts;
  @Autowired ModelProviders providers;
  @Autowired ModelProfiles profiles;
  @Autowired ConversationCoordinator conversations;
  @Autowired ConversationMessageService messages;
  @Autowired ConversationCompactionService compactions;
  @Autowired ConversationStore store;
  @Autowired ApprovalService approvals;
  @Autowired TaskCoordinator tasks;
  @Autowired DataSource dataSource;
  @Autowired CloudTaskAdapter adapter;
  @Autowired SuperAgentHost host;
  @Autowired TaskMapper mapper;
  @Autowired JdbcTemplate jdbc;
  @MockitoSpyBean ExecutionIdentity identity;
  @MockitoBean AgentModelFactory models;

  private final ContractModel script = new ContractModel("synthetic", "write_doc");
  private SessionReference session;
  private String conversation;
  private CloudTaskHandoff handoff;
  private SessionBackend backend;
  private DurableRuntime runtime;

  @DynamicPropertySource
  static void environment(DynamicPropertyRegistry registry) {
    AgentPersistenceAcceptanceIT.environment(registry);
  }

  @BeforeEach
  void open() {
    String owner =
        accounts
            .initialize("contract-" + uuid() + "@example.test", "isolated-contract-password-2026")
            .id();
    session = AgentPersistenceAcceptanceIT.activeSession(owner);
    PersonalModelFixture.select(providers, profiles, owner);
    doReturn(session).when(identity).capture();
    when(models.createBound(any(), any())).thenReturn(script);
    when(models.create(any(), any(), any())).thenReturn(script);
    conversation = conversations.createConversation(session, uuid(), null, null).id();
    // 手工命名后不会另起自动命名模型调用，便于单独核算压缩次数。
    store.renameConversation(owner, conversation, "归档核查");
    reopen();
  }

  @Override
  public ContractModel script() {
    return script;
  }

  @Override
  public void reopen() {
    close();
    backend = PostgresBackend.builder().dataSource(dataSource).build();
    runtime =
        DurableRuntime.builder()
            .backend(backend)
            .harness("donts-cloud", "1", adapter)
            .allowCompletionWakeups(true)
            .harness(new SuperAgentJobs(backend, host))
            .build();
    handoff = forConversation(mapper, backend, session.ownerId(), conversation);
  }

  /** 同库还会跑其他持久层场景。只补送本次会话的业务意图。 */
  static CloudTaskHandoff forConversation(
      TaskMapper mapper, SessionBackend backend, String owner, String conversation) {
    TaskMapper isolated = mock(TaskMapper.class, delegatesTo(mapper));
    doAnswer(ignored -> mapper.pendingConversationHandoffs(owner, conversation))
        .when(isolated)
        .pendingHandoffs("");
    return new CloudTaskHandoff(isolated, backend);
  }

  @AfterEach
  void close() {
    if (runtime != null) runtime.close();
    if (backend != null) backend.close();
  }

  private ThreadKey main() {
    return new ThreadKey(new SessionKey(session.ownerId(), conversation), "main");
  }

  private void run() {
    handoff.flush();
    tick(main());
  }

  private void tick(ThreadKey thread) {
    runtime.tick(thread);
    Throwable failure = runtime.lastFailure(thread);
    if (failure != null) {
      throw new AssertionError("框架执行会话线程失败", failure);
    }
  }

  @Override
  public String post(Input input) {
    var command =
        PostMessageCommand.builder()
            .conversationId(conversation)
            .operationId(input.operation())
            .content(input.text())
            .action(ConversationMessageAction.NEW_TASK)
            .build();
    var accepted = messages.postMessage(command);
    assertThat(accepted.userMessage().operationId()).isEqualTo(input.operation());
    String task = accepted.task().id();
    assertThat(accepted.userMessage().linkedTaskId()).isEqualTo(task);
    run();
    return task;
  }

  @Override
  public void expectConflict(Input changed) {
    assertThatThrownBy(() -> post(changed))
        .isInstanceOfSatisfying(
            BusinessException.class,
            error -> assertThat(error.getCode()).isEqualTo(ErrorCode.OPERATION_CONFLICT));
  }

  @Override
  public List<Exchange> history() {
    var snapshot = store.snapshot(session.ownerId(), conversation);
    var inputs = snapshot.messages().stream().filter(item -> item.role().equals("user")).toList();
    assertThat(snapshot.tasks()).hasSameSizeAs(inputs);
    var archive =
        snapshot.messages().stream()
            .filter(item -> "background_reply".equals(item.kind()))
            .toList();
    List<Exchange> result = new ArrayList<>();
    for (int i = 0; i < inputs.size(); i++) {
      var input = inputs.get(i);
      var task = snapshot.tasks().get(i);
      assertThat(task.id()).isEqualTo(input.linkedTaskId());
      assertThat(task.triggerMessageId()).isEqualTo(input.id());
      String initial =
          archive.stream()
              .filter(msg -> task.id().equals(msg.linkedTaskId()))
              .map(msg -> msg.content())
              .findFirst()
              .orElse(task.answer());
      result.add(new Exchange(input.operationId(), task.id(), input.content(), initial));
    }
    for (var reply : archive) {
      TaskView resumed = find(reply.linkedTaskId());
      assertThat(reply.role()).isEqualTo("assistant");
      assertThat(resumed.wakeStartedAt()).isAfter(inputs.getLast().createdAt());
      result.add(new Exchange(reply.id(), resumed.id(), null, resumed.answer()));
    }
    return result;
  }

  @Override
  public void awaitWake(String task) {
    // 只允许本次会话的官方 Router、Worker 和主线程继续；不启动全库定时扫描。
    var key = new SessionKey(session.ownerId(), conversation);
    String previous = mapper.task(session.ownerId(), task).getWakeId();
    await()
        .atMost(10, TimeUnit.SECONDS)
        .until(
            () -> {
              for (var item : backend.threads(key, null, 16).items()) {
                tick(item.definition().key());
              }
              String current = mapper.task(session.ownerId(), task).getWakeId();
              return current != null && !current.equals(previous);
            });
  }

  @Override
  public Receipt compact(String operation) throws Exception {
    var command = new CompactConversationCommand(operation, null);
    var result = compactions.compact(session, conversation, command).get(10, TimeUnit.SECONDS);
    return new Receipt(result.compactedTurns(), result.summaryChars());
  }

  private TaskView find(String task) {
    return tasks.findView(session.ownerId(), task).orElseThrow();
  }

  @Override
  public String terminal(String task) {
    var view = find(task);
    assertThat(view.blocker()).as(view.status()).isNull();
    return view.status();
  }

  @Override
  public Approval waiting(String task, String operation) {
    var view = find(task);
    assertThat(view.status()).as("阻塞原因 %s", view.blocker()).isEqualTo("waiting_confirmation");
    assertThat(view.proposals()).hasSize(1);
    var proposal = view.proposals().getFirst();
    // 云端先提交业务提案。这里手动推进的 tick 已返回，框架也应已挂起原回合。
    var row = mapper.task(session.ownerId(), task);
    String request = row.getWakeId() == null ? task + ":" + row.getBudgetEpoch() : row.getWakeId();
    var thread = main();
    var receipt = backend.admission(thread, request).orElseThrow();
    var parked = backend.turn(thread, receipt.turnId());
    assertThat(parked.status()).isEqualTo(TurnStatus.WAITING);
    assertThat(parked.waiting()).isNotNull();
    return new Approval(
        task, operation, proposal.id(), proposal.digest(), uuid(), receipt.turnId());
  }

  @Override
  public void reopenForDecision(Approval approval) {
    reopen();
    // 未收到决定时，即使推进一次主线程，也不能重新派发工具或进入模型循环。
    tick(main());
    Approval restored = waiting(approval.task(), approval.operation());
    assertThat(restored.turnId()).isEqualTo(approval.turnId());
    assertThat(restored.id()).isEqualTo(approval.id());
    assertThat(restored.digest()).isEqualTo(approval.digest());
  }

  @Override
  public void approve(Approval approval, boolean replay) {
    var result = approvals.confirm(session, approval.id(), approval.decision(), approval.digest());
    assertThat(result.taskId()).isEqualTo(approval.task());
    run();
  }

  @Override
  public void cancel(Approval approval) {
    tasks.cancel(session.ownerId(), approval.task());
    run();
  }

  @Override
  public Charge charge(String task) {
    var usage = find(task).executionUsage();
    return new Charge(usage.modelAttempts(), usage.inputTokens(), usage.outputTokensUsed());
  }

  @Override
  public List<String> writes() {
    return jdbc.queryForList(
        "SELECT title FROM knowledge_documents WHERE owner_id=? ORDER BY created_at",
        String.class,
        session.ownerId());
  }

  private static String uuid() {
    return UUID.randomUUID().toString();
  }
}
