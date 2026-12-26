package com.donts.backend.agent.infrastructure.engine.model;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyBoolean;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.memory.port.MemoryRecall;
import com.donts.backend.agent.application.model.TaskModelSelections;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelRequestBinding;
import com.donts.backend.agent.application.model.dto.ModelView;
import com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.agent.infrastructure.engine.observability.ModelCallTraceContext;
import com.donts.backend.agent.infrastructure.execution.task.AgentModelGate;
import com.google.genai.errors.ApiException;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ThinkingBlock;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.Model;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Sinks;
import reactor.core.scheduler.Schedulers;

class SelectedTaskModelRetryTest {
  private static RunLease lease() {
    return RunLease.builder().ownerId("owner-1").taskId("task-1").runId("run-1").build();
  }

  private static Msg user() {
    return Msg.builder().role(MsgRole.USER).textContent("hello").build();
  }

  private static ModelRequestBinding bindingFor(String requestId, int remainingModelRequests) {
    return ModelRequestBinding.builder()
        .requestId(requestId)
        .ownerId("owner-1")
        .model(new ModelView("profile-1", "gemini-4-neon", "v1", true, "gemini"))
        .dispatchAllowed(true)
        .options(new ModelExecutionOptions(null, 512, 30))
        .remaining(new ExecutionBudgetRemaining(60_000L, remainingModelRequests))
        .build();
  }

  @Test
  void queuedAndRetriedRequestsRefreshMemoryAndBindingsWithoutSharingPreferencesWithChildren() {
    RunLease lease = lease();
    TaskModelSelections selections = mock(TaskModelSelections.class);
    AgentModelFactory factory = mock(AgentModelFactory.class);
    AgentTracer tracer = mock(AgentTracer.class);
    when(tracer.isEnabled()).thenReturn(true);
    List<String> tracedRequestIds = new CopyOnWriteArrayList<>();
    when(tracer.traceModelStream(any(), anyList(), any(), any(), any()))
        .thenAnswer(
            inv -> {
              ModelCallTraceContext ctx = inv.getArgument(0);
              tracedRequestIds.add(ctx.requestId());
              return inv.getArgument(4);
            });

    List<String> beganIds = new CopyOnWriteArrayList<>();
    List<String> endedIds = new CopyOnWriteArrayList<>();
    when(selections.beginRequest(eq(lease), anyString(), anyBoolean()))
        .thenAnswer(
            inv -> {
              String id = inv.getArgument(1);
              // 每次新尝试开始前，前一次失败的 requestId 必须已完成 endRequest 释放。
              if (!beganIds.isEmpty()) {
                assertThat(endedIds).contains(beganIds.getLast());
              }
              beganIds.add(id);
              return bindingFor(id, 10);
            });
    org.mockito.Mockito.doAnswer(
            inv -> {
              endedIds.add(inv.getArgument(1));
              return null;
            })
        .when(selections)
        .endRequest(eq(lease), anyString());

    AtomicReference<String> preference = new AtomicReference<>("排队前的偏好");
    MemoryRecall memories = mock(MemoryRecall.class);
    when(memories.recall(lease)).thenAnswer(inv -> preference.get());
    List<List<Msg>> sent = new CopyOnWriteArrayList<>();
    AtomicInteger attempts = new AtomicInteger();
    Model raw = mock(Model.class);
    when(raw.getModelName()).thenReturn("gemini-4-neon");
    ChatResponse ok =
        new ChatResponse(
            "resp-3", List.of(TextBlock.builder().text("recovered").build()), null, null, "STOP");
    when(raw.stream(anyList(), any(), any()))
        .thenAnswer(
            inv -> {
              sent.add(inv.getArgument(0));
              int n = attempts.incrementAndGet();
              if (n <= 2) {
                preference.set(n == 1 ? "更正后的偏好" : "");
                return Flux.error(new ApiException(524, "GATEWAY_TIMEOUT", "cloudflare 524"));
              }
              return Flux.just(ok);
            });
    when(factory.createBound(any(), any())).thenReturn(raw);

    SelectedTaskModel model = new SelectedTaskModel(selections, factory, lease);
    AgentModelGate gate = mock(AgentModelGate.class);
    Sinks.One<AgentModelGate.Permit> permission = Sinks.one();
    when(gate.acquire()).thenReturn(permission.asMono());
    model.setModelGate(gate);
    model.bindPersonalMemory(memories, Schedulers.boundedElastic());
    model.setTracer(tracer);
    model.setKeepRunning(() -> true);
    model.setTransientRetryBackoffs(List.of(Duration.ZERO, Duration.ZERO));

    List<Msg> history = List.of(user());
    var pending = model.stream(history, List.of(), null).collectList().toFuture();
    verify(memories, times(0)).recall(lease);
    preference.set("获得许可时的偏好");
    assertThat(permission.tryEmitValue(mock(AgentModelGate.Permit.class)))
        .isEqualTo(Sinks.EmitResult.OK);
    List<ChatResponse> responses =
        pending.orTimeout(5, java.util.concurrent.TimeUnit.SECONDS).join();

    assertThat(responses).containsExactly(ok);
    verify(selections, times(3)).beginRequest(eq(lease), anyString(), anyBoolean());
    assertThat(beganIds).hasSize(3).doesNotHaveDuplicates();
    assertThat(endedIds).containsExactlyElementsOf(beganIds);
    assertThat(tracedRequestIds).containsExactlyElementsOf(beganIds);
    assertThat(sent.get(0)).hasSize(2);
    assertThat(sent.get(0).getFirst().getTextContent())
        .contains("获得许可时的偏好")
        .doesNotContain("排队前的偏好");
    assertThat(sent.get(1)).hasSize(2);
    assertThat(sent.get(1).getFirst().getTextContent())
        .contains("更正后的偏好")
        .doesNotContain("获得许可时的偏好");
    assertThat(sent.get(2)).extracting(Msg::getTextContent).containsExactly("hello");
    preference.set("只应提供给主任务");
    model.setModelGate(new AgentModelGate());
    when(selections.beginDelegatedRequest(eq(lease), anyString()))
        .thenAnswer(inv -> bindingFor(inv.getArgument(1), 10));
    for (var child : List.of(model.forDelegation(), model.forCompaction())) {
      child.stream(history, List.of(), null).blockLast(Duration.ofSeconds(5));
      assertThat(sent.getLast()).extracting(Msg::getTextContent).containsExactly("hello");
    }
    verify(memories, times(3)).recall(lease);
    assertThat(history).hasSize(1);
  }

  @Test
  void neitherReaderNorCompactionRetriesIntoTheLastMainRequest() {
    RunLease lease = lease();
    TaskModelSelections selections = mock(TaskModelSelections.class);
    AgentModelFactory factory = mock(AgentModelFactory.class);
    when(selections.beginDelegatedRequest(eq(lease), anyString()))
        .thenAnswer(inv -> bindingFor(inv.getArgument(1), 2));
    Model raw = mock(Model.class);
    when(raw.stream(anyList(), anyList(), any()))
        .thenReturn(Flux.error(new ApiException(503, "UNAVAILABLE", "temporary")));
    when(factory.createBound(any(), any())).thenReturn(raw);
    SelectedTaskModel model = new SelectedTaskModel(selections, factory, lease);
    model.setModelGate(new AgentModelGate());
    model.setTransientRetryBackoffs(List.of(Duration.ZERO, Duration.ZERO));
    for (var derived : List.of(model.forDelegation(), model.forCompaction())) {
      assertThatThrownBy(
              () ->
                  derived.stream(List.of(user()), List.of(), null).blockLast(Duration.ofSeconds(5)))
          .isInstanceOf(RuntimeException.class);
    }
    verify(selections, times(2)).beginDelegatedRequest(eq(lease), anyString());
    verify(raw, times(2)).stream(anyList(), anyList(), any());
  }

  @Test
  void doesNotRetryAfterEmittingAnyChunk() {
    RunLease lease = lease();
    TaskModelSelections selections = mock(TaskModelSelections.class);
    AgentModelFactory factory = mock(AgentModelFactory.class);
    when(selections.beginRequest(eq(lease), anyString(), anyBoolean()))
        .thenAnswer(inv -> bindingFor(inv.getArgument(1), 10));

    Model raw = mock(Model.class);
    when(raw.getModelName()).thenReturn("gemini-4-neon");
    ChatResponse thinkingChunk =
        new ChatResponse(
            "resp-1",
            List.of(ThinkingBlock.builder().thinking("thinking step").build()),
            null,
            null,
            null);
    when(raw.stream(anyList(), any(), any()))
        .thenReturn(
            Flux.concat(
                Flux.just(thinkingChunk),
                Flux.error(new ApiException(524, "GATEWAY_TIMEOUT", "cloudflare 524"))));
    when(factory.createBound(any(), any())).thenReturn(raw);

    SelectedTaskModel model = new SelectedTaskModel(selections, factory, lease);
    model.setModelGate(new AgentModelGate());
    model.setKeepRunning(() -> true);
    model.setTransientRetryBackoffs(List.of(Duration.ZERO, Duration.ZERO));

    assertThatThrownBy(
            () ->
                model.stream(List.of(user()), List.of(), null)
                    .collectList()
                    .block(Duration.ofSeconds(5)))
        .isInstanceOf(RuntimeException.class);
    verify(selections, times(1)).beginRequest(eq(lease), anyString(), anyBoolean());
  }

  @Test
  void doesNotRetryWhenCancelledOrNonTransient400() {
    RunLease lease = lease();

    // 1. keepRunning() == false 时零重试。
    TaskModelSelections cancelledSelections = mock(TaskModelSelections.class);
    AgentModelFactory cancelledFactory = mock(AgentModelFactory.class);
    when(cancelledSelections.beginRequest(eq(lease), anyString(), anyBoolean()))
        .thenAnswer(inv -> bindingFor(inv.getArgument(1), 10));
    Model raw524 = mock(Model.class);
    when(raw524.stream(anyList(), any(), any()))
        .thenReturn(Flux.error(new ApiException(524, "GATEWAY_TIMEOUT", "cloudflare 524")));
    when(cancelledFactory.createBound(any(), any())).thenReturn(raw524);

    SelectedTaskModel cancelledModel =
        new SelectedTaskModel(cancelledSelections, cancelledFactory, lease);
    cancelledModel.setModelGate(new AgentModelGate());
    cancelledModel.setKeepRunning(() -> false);
    cancelledModel.setTransientRetryBackoffs(List.of(Duration.ZERO, Duration.ZERO));

    assertThatThrownBy(
            () ->
                cancelledModel.stream(List.of(user()), List.of(), null)
                    .blockLast(Duration.ofSeconds(5)))
        .isInstanceOf(RuntimeException.class);
    verify(cancelledSelections, times(1)).beginRequest(eq(lease), anyString(), anyBoolean());

    // 2. 非瞬态 HTTP 400 错误零重试。
    TaskModelSelections badReqSelections = mock(TaskModelSelections.class);
    AgentModelFactory badReqFactory = mock(AgentModelFactory.class);
    when(badReqSelections.beginRequest(eq(lease), anyString(), anyBoolean()))
        .thenAnswer(inv -> bindingFor(inv.getArgument(1), 10));
    Model raw400 = mock(Model.class);
    when(raw400.stream(anyList(), any(), any()))
        .thenReturn(Flux.error(new ApiException(400, "INVALID_ARGUMENT", "bad request")));
    when(badReqFactory.createBound(any(), any())).thenReturn(raw400);

    SelectedTaskModel badReqModel = new SelectedTaskModel(badReqSelections, badReqFactory, lease);
    badReqModel.setModelGate(new AgentModelGate());
    badReqModel.setKeepRunning(() -> true);
    badReqModel.setTransientRetryBackoffs(List.of(Duration.ZERO, Duration.ZERO));

    assertThatThrownBy(
            () ->
                badReqModel.stream(List.of(user()), List.of(), null)
                    .blockLast(Duration.ofSeconds(5)))
        .isInstanceOf(RuntimeException.class);
    verify(badReqSelections, times(1)).beginRequest(eq(lease), anyString(), anyBoolean());
  }
}
