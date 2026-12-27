package com.donts.backend.agent.infrastructure.engine.observability.cloud;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.approval.ApprovalService;
import com.donts.backend.agent.application.approval.dto.AutoApplyDocumentResult;
import com.donts.backend.agent.application.approval.dto.CreateProposalContent;
import com.donts.backend.agent.application.approval.dto.PreparedProposalBody;
import com.donts.backend.agent.application.approval.dto.ProposalKind;
import com.donts.backend.agent.application.approval.dto.ProposalStatus;
import com.donts.backend.agent.application.approval.dto.ProposalSummary;
import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.execution.port.ExecutionHistoryStore;
import com.donts.backend.agent.application.model.cloud.TaskModelSelections;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelRequestBinding;
import com.donts.backend.agent.application.model.dto.ModelView;
import com.donts.backend.agent.application.sandbox.dto.ExecutionInputs;
import com.donts.backend.agent.application.task.cloud.dto.DocumentWorkflowInput;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.DelegatedTaskBatch;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.agent.application.task.dto.DocumentWorkflowSource;
import com.donts.backend.agent.application.task.dto.DocumentWorkflowView;
import com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.domain.task.model.ApprovalMode;
import com.donts.backend.agent.infrastructure.engine.context.ContextCompactionMiddleware;
import com.donts.backend.agent.infrastructure.engine.delegation.DelegatedScope;
import com.donts.backend.agent.infrastructure.engine.delegation.DelegatedTaskEngine;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelGate;
import com.donts.backend.agent.infrastructure.engine.model.ModelRequestObservation;
import com.donts.backend.agent.infrastructure.engine.model.ModelWindowSpec;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.model.provider.AgentModelFactory;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.agent.infrastructure.engine.observability.ModelCallTraceContext;
import com.donts.backend.agent.infrastructure.engine.observability.TraceRequest;
import com.donts.backend.agent.infrastructure.engine.workflow.DocumentWorkflow;
import com.donts.backend.agent.infrastructure.engine.workflow.DocumentWorkflowExecutor;
import com.donts.backend.agent.infrastructure.persistence.task.DocumentWorkflowProgress;
import com.donts.backend.identity.api.ExecutionIdentity;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import com.donts.testing.agent.provider.ModelTestFactory;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.event.AgentEvent;
import io.agentscope.core.event.ToolResultEndEvent;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolResultState;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.middleware.ActingInput;
import io.agentscope.core.middleware.ReasoningInput;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.ChatUsage;
import io.agentscope.core.model.GenerateOptions;
import io.agentscope.core.model.Model;
import io.agentscope.core.model.ToolSchema;
import io.agentscope.core.state.AgentState;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.ToolCallParam;
import io.opentelemetry.api.common.AttributeKey;
import io.opentelemetry.api.trace.Span;
import io.opentelemetry.context.Context;
import io.opentelemetry.context.Scope;
import io.opentelemetry.sdk.OpenTelemetrySdk;
import io.opentelemetry.sdk.testing.exporter.InMemorySpanExporter;
import io.opentelemetry.sdk.trace.SdkTracerProvider;
import io.opentelemetry.sdk.trace.data.SpanData;
import io.opentelemetry.sdk.trace.export.SimpleSpanProcessor;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.Supplier;
import java.util.stream.Collectors;
import org.junit.jupiter.api.Test;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;
import reactor.core.scheduler.Schedulers;

class AgentExecutionTracingIntegrationTest {

  @Test
  void selectedTaskModelEmitsRealModelNameAndPropagatesTracerToDerivedModels() {
    InMemorySpanExporter exporter = InMemorySpanExporter.create();
    SdkTracerProvider provider =
        SdkTracerProvider.builder().addSpanProcessor(SimpleSpanProcessor.create(exporter)).build();
    OpenTelemetrySdk sdk = OpenTelemetrySdk.builder().setTracerProvider(provider).build();
    try {
      AgentTracer tracer = new AgentTracer(sdk, true, "test");
      RunLease lease = traceLease("1");
      TaskModelSelections selections = mock(TaskModelSelections.class);
      AgentModelFactory factory = ModelTestFactory.mockProvider();
      ModelView view = new ModelView("profile-1", "Gemini 2.5 Pro", "ver-1", true, "gemini");
      ExecutionBudgetRemaining remaining = new ExecutionBudgetRemaining(60_000L, 10);
      ModelExecutionOptions options = ModelExecutionOptions.defaults();
      ModelRequestBinding binding =
          ModelRequestBinding.builder()
              .requestId("req-1")
              .ownerId("owner-1")
              .taskId("task-1")
              .runId("run-1")
              .selectionRevision(1L)
              .model(view)
              .options(options)
              .remaining(remaining)
              .dispatchAllowed(true)
              .build();
      when(selections.beginRequest(eq(lease), any(), eq(false))).thenReturn(binding);
      when(selections.beginDelegatedRequest(eq(lease), any())).thenReturn(binding);

      Model fakeProviderModel =
          new Model() {
            @Override
            public Flux<ChatResponse> stream(
                List<Msg> messages, List<ToolSchema> tools, GenerateOptions opts) {
              return Flux.just(
                  ChatResponse.builder()
                      .id("resp-real")
                      .content(List.of(TextBlock.builder().text("完整真实回答").build()))
                      .usage(
                          ChatUsage.builder()
                              .inputTokens(120)
                              .cachedTokens(20)
                              .outputTokens(45)
                              .reasoningTokens(15)
                              .build())
                      .finishReason("STOP")
                      .build());
            }

            @Override
            public String getModelName() {
              return "gemini-2.5-pro";
            }
          };
      when(factory.createBound(eq(binding), any(ModelRequestObservation.class)))
          .thenReturn(fakeProviderModel);

      SelectedTaskModel main = new SelectedTaskModel(selections, factory, lease);
      main.setModelGate(new AgentModelGate());
      main.setTracer(tracer);

      List<Msg> prompt = List.of(Msg.builder().role(MsgRole.USER).textContent("问题内容").build());
      main.stream(prompt, List.of(), null).collectList().block();
      main.forCompaction().stream(prompt, List.of(), null).collectList().block();

      assertThat(exporter.getFinishedSpanItems()).hasSize(2);
      SpanData mainGen = exporter.getFinishedSpanItems().get(0);
      SpanData compactionGen = exporter.getFinishedSpanItems().get(1);
      assertThat(
              mainGen
                  .getAttributes()
                  .get(AttributeKey.stringKey("langfuse.observation.model.name")))
          .isEqualTo("gemini-2.5-pro");
      assertThat(mainGen.getAttributes().get(AttributeKey.stringKey("langfuse.observation.input")))
          .contains("问题内容");
      assertThat(mainGen.getAttributes().get(AttributeKey.stringKey("langfuse.observation.output")))
          .contains("完整真实回答");
      assertThat(
              compactionGen
                  .getAttributes()
                  .get(AttributeKey.booleanKey("langfuse.observation.metadata.compaction")))
          .isTrue();
    } finally {
      provider.close();
    }
  }

  @Test
  void delegateTasksToolLinksSubagentSpanUnderParentToolSpanAcrossContextIsolation() {
    InMemorySpanExporter exporter = InMemorySpanExporter.create();
    SdkTracerProvider provider =
        SdkTracerProvider.builder().addSpanProcessor(SimpleSpanProcessor.create(exporter)).build();
    OpenTelemetrySdk sdk = OpenTelemetrySdk.builder().setTracerProvider(provider).build();
    try {
      AgentTracer tracer = new AgentTracer(sdk, true, "test");
      Map<String, String> captured = new ConcurrentHashMap<>();
      Model childModel =
          tracer.wrapModel(
              new Model() {
                @Override
                public Flux<ChatResponse> stream(
                    List<Msg> messages, List<ToolSchema> tools, GenerateOptions options) {
                  return Flux.just(
                      ChatResponse.builder()
                          .id("child-resp-1")
                          .content(List.of(TextBlock.builder().text("子任务调研结论").build()))
                          .finishReason("STOP")
                          .build());
                }

                @Override
                public String getModelName() {
                  return "gpt-5.4";
                }
              },
              ModelCallTraceContext.builder()
                  .modelName("gpt-5.4")
                  .apiStyle("responses")
                  .metadata(Map.of("delegated", true))
                  .build());

      AgentTool tool =
          DelegatedTaskEngine.tool(
              DelegatedScope.KNOWLEDGE,
              Schedulers.boundedElastic(),
              (call, input) -> {
                captured.put(call, BackgroundTraceContext.capture());
                DelegatedTaskView child =
                    DelegatedTaskView.builder()
                        .id("child-" + call)
                        .role("调研员")
                        .goal(input.getFirst().goal())
                        .status("running")
                        .maxIterations(12)
                        .build();
                return new DelegatedTaskBatch(List.of(child), true, Set.of());
              });
      // 同一批有两个同名工具，后台任务必须按调用 ID 找到各自的父 Span。
      ActingInput batch =
          new ActingInput(List.of(delegation("call-a", "查资料"), delegation("call-b", "核对出处")));
      Span root = sdk.getTracer("test").spanBuilder("agent-parent").startSpan();
      try (Scope ignored = root.makeCurrent()) {
        List<AgentEvent> events =
            tracer
                .middleware("DontsApp")
                .onActing(
                    null,
                    null,
                    batch,
                    acting ->
                        Flux.fromIterable(acting.toolCalls()).flatMap(call -> invoke(tool, call)))
                .collectList()
                .block();
        assertThat(events).hasSize(2);
      } finally {
        root.end();
      }

      assertThat(captured).containsOnlyKeys("call-a", "call-b");
      AttributeKey<String> callId = AttributeKey.stringKey("gen_ai.tool.call.id");
      Map<String, SpanData> parents =
          exporter.getFinishedSpanItems().stream()
              .filter(span -> "execute_tool delegate_tasks".equals(span.getName()))
              .collect(Collectors.toMap(span -> span.getAttributes().get(callId), span -> span));
      assertThat(parents).containsOnlyKeys("call-a", "call-b");
      parents.forEach(
          (id, parent) -> {
            assertThat(parent.getParentSpanId()).isEqualTo(root.getSpanContext().getSpanId());
            Span restoredTool = Span.fromContext(BackgroundTraceContext.restore(captured.get(id)));
            assertThat(restoredTool.getSpanContext().getSpanId()).isEqualTo(parent.getSpanId());
          });

      // 后台执行与父工具不共享线程和 Reactor Context，仅从已持久化的 traceparent 恢复。
      Context restored = BackgroundTraceContext.restore(captured.get("call-b"));
      Span reviewer =
          tracer.startSpan(
              TraceRequest.builder()
                  .spanName("dontsapp.subagent.调研员")
                  .observationType("agent")
                  .build(),
              restored);
      try {
        childModel.stream(List.of(), List.of(), null)
            .contextWrite(tracer.isolatedReactorContext(Context.root().with(reviewer)))
            .blockLast();
      } finally {
        reviewer.end();
      }

      List<SpanData> spans = exporter.getFinishedSpanItems();
      SpanData parentData = parents.get("call-b");
      SpanData subagentData = findByName(spans, "dontsapp.subagent.调研员");
      SpanData childGenData = findByName(spans, "chat gpt-5.4");

      assertThat(subagentData.getTraceId()).isEqualTo(parentData.getTraceId());
      assertThat(subagentData.getParentSpanId()).isEqualTo(parentData.getSpanId());
      assertThat(childGenData.getTraceId()).isEqualTo(parentData.getTraceId());
      assertThat(childGenData.getParentSpanId()).isEqualTo(subagentData.getSpanId());
    } finally {
      provider.close();
    }
  }

  @Test
  void documentWorkflowExecutorEmitsWorkflowRootSpanWithSessionAndUser() {
    InMemorySpanExporter exporter = InMemorySpanExporter.create();
    SdkTracerProvider provider =
        SdkTracerProvider.builder().addSpanProcessor(SimpleSpanProcessor.create(exporter)).build();
    OpenTelemetrySdk sdk = OpenTelemetrySdk.builder().setTracerProvider(provider).build();
    try {
      AgentTracer tracer = new AgentTracer(sdk, true, "prod");
      RunLease lease = traceLease("wf");
      TaskFence directFence =
          new TaskFence() {
            @Override
            public <T> T fenced(RunLease l, Supplier<T> action) {
              return action.get();
            }

            @Override
            public void assertActive(RunLease l) {}
          };
      String opId = java.util.UUID.randomUUID().toString();
      CreateProposalContent createContent = new CreateProposalContent(opId, "整理笔记", "正文");
      DocumentWorkflow.WorkflowDraft draft =
          new DocumentWorkflow.WorkflowDraft("prop-wf", opId, createContent, null);
      DocumentWorkflowProgress progress = mock(DocumentWorkflowProgress.class);
      when(progress.get(lease, "review_workflow_draft", DocumentWorkflow.WorkflowDraft.class))
          .thenReturn(draft);
      DocumentWorkflowSource source =
          new DocumentWorkflowSource(
              DocumentWorkflowView.builder()
                  .type(DocumentWorkflowInput.ORGANIZE_CAPTURE)
                  .captureId("cap-1")
                  .captureRevision(1L)
                  .build(),
              "digest-wf",
              "note",
              null,
              "auto");
      PreparedProposalBody staged = new PreparedProposalBody("prop-wf", "digest-wf", null);
      ProposalSummary summary =
          ProposalSummary.builder()
              .id("prop-wf")
              .taskId(lease.taskId())
              .kind(ProposalKind.DOCUMENT_CREATE.getCode())
              .targetId(opId)
              .baseRevision(0L)
              .goalRevision(1L)
              .summary("整理笔记")
              .digest("digest-wf")
              .status(ProposalStatus.PENDING.getCode())
              .expiresAt(Instant.now().plusSeconds(300))
              .build();
      ExecutionIdentity identity = mock(ExecutionIdentity.class);
      when(identity.isActive(new SessionReference("owner-wf", "sess-wf"))).thenReturn(true);
      ApprovalService approvalService = mock(ApprovalService.class);
      when(approvalService.stageWorkflowBody(eq(lease), eq("prop-wf"), any())).thenReturn(staged);
      when(approvalService.freezeWorkflow(eq(lease), eq(opId), any(), eq(staged)))
          .thenReturn(summary);
      when(approvalService.tryAutoApplyDocument(lease, "prop-wf"))
          .thenReturn(AutoApplyDocumentResult.APPLIED);

      DocumentWorkflowExecutor executor =
          new DocumentWorkflowExecutor(
              List.of(), progress, approvalService, directFence, identity, tracer);

      CapabilitySnapshot caps =
          CapabilitySnapshot.builder()
              .schemaVersion(CapabilitySnapshot.CURRENT_SCHEMA_VERSION)
              .taskId(lease.taskId())
              .admissionGoalRevision(1L)
              .toolNames(Set.of())
              .askToolNames(Set.of())
              .artifactKinds(Set.of())
              .mcpScopes(List.of())
              .skills(List.of())
              .sandboxEnabled(false)
              .executionInputs(ExecutionInputs.empty())
              .approvalMode(ApprovalMode.BYPASS)
              .build();
      RunInput runInput =
          RunInput.builder().lease(lease).goal("整理卡片").workflow(source).capabilities(caps).build();

      EngineRunResult outcome = executor.run(runInput, () -> true);
      assertThat(outcome).isInstanceOf(EngineRunResult.Completed.class);

      SpanData span = exporter.getFinishedSpanItems().getFirst();
      assertThat(span.getName()).isEqualTo("dontsapp.workflow.organize_capture");
      assertThat(span.getAttributes().get(AttributeKey.stringKey("langfuse.session.id")))
          .isEqualTo("conv-wf");
      assertThat(span.getAttributes().get(AttributeKey.stringKey("langfuse.user.id")))
          .isEqualTo("owner-wf");
      assertThat(span.getAttributes().get(AttributeKey.stringKey("langfuse.observation.output")))
          .contains("文章已创建");
    } finally {
      provider.close();
    }
  }

  @Test
  void contextCompactionMiddlewareNestsCompactionSpanUnderParentTrace() {
    InMemorySpanExporter exporter = InMemorySpanExporter.create();
    SdkTracerProvider provider =
        SdkTracerProvider.builder().addSpanProcessor(SimpleSpanProcessor.create(exporter)).build();
    OpenTelemetrySdk sdk = OpenTelemetrySdk.builder().setTracerProvider(provider).build();
    try {
      AgentTracer tracer = new AgentTracer(sdk, true, "test");
      RunLease lease = traceLease("c");
      Model compactionModel =
          tracer.wrapModel(
              new Model() {
                @Override
                public Flux<ChatResponse> stream(
                    List<Msg> messages, List<ToolSchema> tools, GenerateOptions options) {
                  return Flux.just(
                      ChatResponse.builder()
                          .id("cmp-1")
                          .content(List.of(TextBlock.builder().text("## 压缩交接摘要\n已保留重点").build()))
                          .finishReason("STOP")
                          .build());
                }

                @Override
                public String getModelName() {
                  return "gpt-5.4-mini";
                }
              },
              ModelCallTraceContext.builder()
                  .modelName("gpt-5.4-mini")
                  .apiStyle("responses")
                  .metadata(Map.of("compaction", true))
                  .build());
      ModelWindowSpec smallWindow =
          new ModelWindowSpec(
              "gpt-5.4-mini", new ModelExecutionOptions(null, 512, 60, "explicit", 8192));
      ContextCompactionMiddleware compaction =
          new ContextCompactionMiddleware(
              compactionModel,
              mock(ExecutionHistoryStore.class),
              lease,
              () -> smallWindow,
              () -> true,
              Schedulers.boundedElastic(),
              Schedulers.boundedElastic(),
              tracer);
      String huge = "上下文内容".repeat(4000);
      List<Msg> historyMsgs =
          List.of(
              Msg.builder().role(MsgRole.USER).textContent(huge).build(),
              Msg.builder().role(MsgRole.ASSISTANT).textContent(huge).build(),
              Msg.builder().role(MsgRole.USER).textContent("问题 2").build(),
              Msg.builder().role(MsgRole.ASSISTANT).textContent("回答 2").build(),
              Msg.builder().role(MsgRole.USER).textContent("问题 3").build(),
              Msg.builder().role(MsgRole.ASSISTANT).textContent("回答 3").build());
      AgentState state = AgentState.builder().sessionId("run-c").userId("owner-c").build();
      state.contextMutable().addAll(historyMsgs);
      RuntimeContext runtimeContext = RuntimeContext.builder().agentState(state).build();

      Span root =
          tracer.startSpan(
              TraceRequest.builder()
                  .spanName("dontsapp.agent.run")
                  .observationType("agent")
                  .build());
      try (Scope ignored = root.makeCurrent()) {
        List<AgentEvent> events =
            compaction
                .onReasoning(
                    null,
                    runtimeContext,
                    new ReasoningInput(historyMsgs, List.of(), null),
                    in -> Flux.empty())
                .collectList()
                .block();
        assertThat(events).isEmpty();
      } finally {
        root.end();
      }

      List<SpanData> spans = exporter.getFinishedSpanItems();
      SpanData rootSpan = findByName(spans, "dontsapp.agent.run");
      SpanData compactionSpan = findByName(spans, "dontsapp.context.compaction");
      SpanData genSpan = findByName(spans, "chat gpt-5.4-mini");
      assertThat(compactionSpan.getParentSpanId()).isEqualTo(rootSpan.getSpanId());
      assertThat(genSpan.getParentSpanId()).isEqualTo(compactionSpan.getSpanId());
    } finally {
      provider.close();
    }
  }

  private static ToolUseBlock delegation(String id, String goal) {
    return ToolUseBlock.builder()
        .id(id)
        .name("delegate_tasks")
        .input(Map.of("assignments", List.of(Map.of("goal", goal, "role", "调研员"))))
        .build();
  }

  private static Mono<AgentEvent> invoke(AgentTool tool, ToolUseBlock call) {
    ToolCallParam param = ToolCallParam.builder().toolUseBlock(call).input(call.getInput()).build();
    return tool.callAsync(param)
        .map(
            result ->
                new ToolResultEndEvent(
                    "reply-1", result.getId(), result.getName(), ToolResultState.SUCCESS));
  }

  private static RunLease traceLease(String suffix) {
    return RunLease.builder()
        .runId("run-" + suffix)
        .taskId("task-" + suffix)
        .conversationId("conv-" + suffix)
        .ownerId("owner-" + suffix)
        .sessionDigest("sess-" + suffix)
        .fencing(1L)
        .goalRevision(1L)
        .build();
  }

  private static SpanData findByName(List<SpanData> spans, String name) {
    return spans.stream().filter(item -> name.equals(item.getName())).findFirst().orElseThrow();
  }
}
