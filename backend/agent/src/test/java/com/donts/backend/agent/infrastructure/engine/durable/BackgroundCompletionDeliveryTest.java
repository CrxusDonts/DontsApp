package com.donts.backend.agent.infrastructure.engine.durable;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.conversation.dto.ConversationMessageCommand;
import com.donts.backend.agent.application.conversation.dto.ConversationMessageRole;
import com.donts.backend.agent.application.conversation.port.ConversationStore;
import com.donts.backend.agent.application.task.TaskCoordinator;
import com.donts.backend.agent.application.task.port.TaskStore;
import com.donts.backend.agent.domain.task.model.AgentTask;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.infrastructure.engine.delegation.BackgroundReportModel;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Job;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Result;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Task;
import com.donts.backend.agent.infrastructure.execution.task.AgentWorker;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationMapper;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationMessageRow;
import com.donts.backend.agent.infrastructure.persistence.task.TaskMapper;
import com.donts.backend.identity.api.ExecutionIdentity;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.Model;
import io.agentscope.durable.DurableRuntime;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.SessionSpec;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.SessionBackend;
import io.agentscope.extensions.durable.jdbc.LocalBackend;
import java.nio.file.Path;
import java.util.List;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import reactor.core.publisher.Flux;

class BackgroundCompletionDeliveryTest {
  private static final SessionKey SESSION = new SessionKey("owner", "chat");
  private static final ThreadKey MAIN = new ThreadKey(SESSION, "main");
  private static final Job JOB = new Job(new Task("owner", "chat", "task"), "child", "job");
  private static final Result RESULT = new Result(JOB, "finished", "succeeded", "第三章共有四份资料", false);
  private final ConversationStore conversations = mock(ConversationStore.class);
  private final ConversationMapper messages = mock(ConversationMapper.class);
  private final BackgroundReportModel reports = mock(BackgroundReportModel.class);
  private final ExecutionIdentity devices = mock(ExecutionIdentity.class);
  private final TaskStore tasks = mock(TaskStore.class);
  private final TaskMapper handoffs = mock(TaskMapper.class);
  private final AgentWorker worker = mock(AgentWorker.class);
  private final AtomicReference<ConversationMessageCommand> saved = new AtomicReference<>();
  @TempDir Path directory;

  @Test
  void wakesTheIdleMainThreadOnceAndPublishesOnlyTheBoundedAssistantReplyAfterRestart() {
    when(devices.isActive(any())).thenReturn(true);
    Model model = mock(Model.class, org.mockito.Mockito.CALLS_REAL_METHODS);
    when(model.getModelName()).thenReturn("report-test");
    when(model.stream(anyList(), any(), any()))
        .thenAnswer(
            invocation -> {
              List<Msg> inputs = invocation.getArgument(0);
              assertThat(inputs)
                  .extracting(Msg::getTextContent)
                  .anyMatch(value -> value.contains("第三章共有四份资料"));
              List<?> tools = invocation.getArgument(1);
              assertThat(tools).isNullOrEmpty();
              TextBlock answer = TextBlock.builder().text("第三章的四份资料已整理完毕。").build();
              ChatResponse response =
                  ChatResponse.builder().content(List.of(answer)).finishReason("stop").build();
              return Flux.just(response);
            });
    when(reports.openReportModel(eq(RESULT))).thenReturn(model);
    try (SessionBackend backend = LocalBackend.open(directory)) {
      backend.create(new SessionSpec(SESSION, CloudTaskHandoff.BINDING, null));
      BackgroundCompletionDelivery delivery = service(backend);
      delivery.wake(RESULT);
      delivery.wake(RESULT);
      assertThat(backend.admission(MAIN, RESULT.wakeId())).isPresent();
    }
    try (SessionBackend backend = LocalBackend.open(directory);
        DurableRuntime runtime = runtime(backend)) {
      runtime.tick(MAIN);
      if (runtime.lastFailure(MAIN) != null) {
        throw new AssertionError("主会话未收到完成回执", runtime.lastFailure(MAIN));
      }
      service(backend).wake(RESULT);
      runtime.tick(MAIN);
      if (runtime.lastFailure(MAIN) != null) {
        throw new AssertionError("主会话未收到完成回执", runtime.lastFailure(MAIN));
      }
      String turn = backend.admission(MAIN, RESULT.wakeId()).orElseThrow().turnId();
      assertThat(backend.turn(MAIN, turn).status()).isEqualTo(TurnStatus.SUCCEEDED);
      assertThat(saved.get().content()).isEqualTo("第三章的四份资料已整理完毕。");
      assertThat(saved.get().role()).isEqualTo(ConversationMessageRole.ASSISTANT);
      assertThat(saved.get().operationId()).isNull();
      assertThat(saved.get().linkedTaskId()).isNull();
      assertThat(saved.get().conversationId()).isEqualTo("chat");
      verify(conversations).appendMessage(any());
      verify(reports).openReportModel(RESULT);
      verify(worker, never()).execute(any(), any(), any());
    }
  }

  @Test
  void skipsCancelledFailedAndRevokedWorkBeforeInference() {
    try (SessionBackend backend = LocalBackend.open(directory);
        DurableRuntime runtime = runtime(backend)) {
      backend.create(new SessionSpec(SESSION, CloudTaskHandoff.BINDING, null));
      BackgroundCompletionDelivery delivery = service(backend);
      delivery.wake(new Result(JOB, "cancelled", "cancelled", "内部内容", false));
      delivery.wake(new Result(JOB, "failed", "failed", "内部内容", false));
      delivery.wake(RESULT);
      runtime.tick(MAIN);
      if (runtime.lastFailure(MAIN) != null) {
        throw new AssertionError("主会话未收到完成回执", runtime.lastFailure(MAIN));
      }
      verify(reports, never()).openReportModel(any());
      verify(conversations, never()).appendMessage(any());
      assertThat(backend.admission(MAIN, RESULT.wakeId())).isPresent();
    }
  }

  private DurableRuntime runtime(SessionBackend backend) {
    CloudTaskAdapter adapter =
        new CloudTaskAdapter(
            mock(TaskCoordinator.class), tasks, mock(TaskMapper.class), service(backend), worker);
    return new CloudRuntimeConfiguration().agentDurableRuntime(backend, adapter, List.of());
  }

  private BackgroundCompletionDelivery service(SessionBackend backend) {
    AgentTask parent =
        AgentTask.builder()
            .ownerId("owner")
            .id("task")
            .conversationId("chat")
            .goal("核对第三章")
            .answer("我正在核对。")
            .goalRevision(1)
            .budgetEpoch(1)
            .status(TaskStatus.COMPLETED)
            .sessionDigest("device")
            .build();
    when(tasks.loadAggregate("owner", "task")).thenReturn(parent);
    when(messages.findMessageById(eq("owner"), eq("chat"), anyString()))
        .thenAnswer(invocation -> saved.get() == null ? null : mock(ConversationMessageRow.class));
    doAnswer(
            invocation -> {
              saved.set(invocation.getArgument(0));
              return null;
            })
        .when(conversations)
        .appendMessage(any());
    return new BackgroundCompletionDelivery(
        reports,
        new CloudTaskHandoff(handoffs, backend),
        tasks,
        conversations,
        messages,
        devices,
        new TransactionTemplate(mock(PlatformTransactionManager.class)));
  }
}
