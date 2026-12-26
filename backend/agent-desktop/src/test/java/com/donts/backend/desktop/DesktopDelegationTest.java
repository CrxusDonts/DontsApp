package com.donts.backend.desktop;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.Mockito.*;

import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.application.sandbox.dto.ExecutionInputs;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.infrastructure.engine.context.ContextCompactionMiddleware;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelFactory;
import com.donts.backend.agent.infrastructure.engine.model.ModelWindowSpec;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.agent.infrastructure.execution.task.AgentModelGate;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.desktop.workspace.WorkspaceTools;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.message.ContentBlock;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.middleware.ReasoningInput;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.ChatUsage;
import io.agentscope.core.model.Model;
import io.agentscope.core.model.ToolSchema;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.ToolCallParam;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.BasicFileAttributes;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CancellationException;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.Consumer;
import java.util.stream.IntStream;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Sinks;
import reactor.core.scheduler.Schedulers;
import tools.jackson.databind.JsonNode;

/** 模型输出和主进程持久化用 Mockito 驱动，委派、工具、真实文件、请求绑定和用量都走产品代码。 */
class DesktopDelegationTest {
  @TempDir Path temp;
  private final Model provider = mock(Model.class);
  private final LocalRun run = mock(LocalRun.class);
  private final RunLease lease =
      RunLease.builder().ownerId("owner").runId("run").taskId("task").goalRevision(1).build();
  private final Sinks.Empty<Void> stop = Sinks.empty();
  private final Map<String, DesktopChildReport> reports = new ConcurrentHashMap<>();
  private final CapabilitySnapshot snapshot =
      CapabilitySnapshot.builder()
          .schemaVersion(CapabilitySnapshot.CURRENT_SCHEMA_VERSION)
          .taskId("task")
          .admissionGoalRevision(1)
          .toolNames(
              Set.of(
                  "list_files",
                  "search_files",
                  "read_file",
                  "write_file",
                  "edit_file",
                  "execute",
                  "mcp_call",
                  "memory",
                  "delegate_tasks",
                  "tool_search",
                  "load_skill",
                  "show_interactive"))
          .askToolNames(Set.of("write_file", "edit_file", "execute"))
          .artifactKinds(Set.of())
          .mcpScopes(List.of())
          .executionInputs(new ExecutionInputs(List.of(), "UTC", false, List.of()))
          .build();
  private LocalModels models;
  private SelectedTaskModel selected;
  private Path project;
  private Conversation.Grant grant;

  @BeforeEach
  void prepare() throws Exception {
    project = Files.createDirectory(temp.resolve("project"));
    grant =
        new Conversation.Grant(
            project.toString(),
            Files.readAttributes(project, BasicFileAttributes.class).fileKey().toString());
    when(run.lease()).thenReturn(lease);
    when(run.deadline()).thenReturn(Instant.now().plusSeconds(120));
    when(run.keepRunning()).thenReturn(true);
    when(run.cancelSignal()).thenReturn(stop.asMono());
    Conversation.Input input =
        new Conversation.Input("operation", "仅父对话可见", "openai", "gpt-6.2-sol", "execute");
    models = new LocalModels(run, snapshot, input, "synthetic");
    AgentModelFactory factory = mock(AgentModelFactory.class);
    when(factory.createBound(any(), any())).thenReturn(provider);
    when(provider.getModelName()).thenReturn(input.model());
    selected = new SelectedTaskModel(models, factory, lease);
    selected.setKeepRunning(run::keepRunning);
    selected.setModelGate(new AgentModelGate());
  }

  @Test
  void independentReviewersUseOnlyFreshLocalReadsShareParentMeterAndReplayOnce() throws Exception {
    Files.writeString(project.resolve("a.md"), "ALPHA-119");
    AgentTool tool = tool(grant);
    assertThat(tool.isReadOnly()).isTrue();
    assertThatThrownBy(
            () ->
                invoke(
                    tool,
                    "override",
                    Map.of(
                        "assignments",
                        List.of(
                            Map.of(
                                "goal", "核对文件", "tools", List.of("execute", "delegate_tasks"))))))
        .isInstanceOfSatisfying(
            BusinessException.class,
            ex -> assertThat(ex.getCode()).isEqualTo(ErrorCode.INVALID_INPUT));
    assertThat(reports).isEmpty();
    AtomicInteger arrivals = new AtomicInteger();
    Sinks.Empty<Void> both = Sinks.empty();
    when(provider.stream(anyList(), any(), any()))
        .thenAnswer(
            inv -> {
              List<Msg> messages = inv.getArgument(0);
              List<ToolSchema> tools = inv.getArgument(1);
              assertThat(tools)
                  .extracting(ToolSchema::getName)
                  .containsExactlyInAnyOrder("list_files", "read_file", "search_files");
              assertThat(messages.getFirst().getRole()).isEqualTo(MsgRole.SYSTEM);
              if (messages.getLast().getRole() == MsgRole.TOOL) {
                ToolResultBlock result =
                    (ToolResultBlock) messages.getLast().getContent().getFirst();
                assertThat(text(result)).contains("ALPHA-119");
                return answer("核实 ALPHA-119");
              }
              assertThat(messages).hasSize(2);
              String assignment = messages.getLast().getTextContent();
              assertThat(assignment).doesNotContain("仅父对话可见");
              boolean read = assignment.contains("核对文件");
              if (!read) {
                assertThat(assignment).doesNotContain("单独资料");
              }
              if (arrivals.incrementAndGet() == 2) {
                both.tryEmitEmpty();
              }
              return both.asMono()
                  .thenMany(
                      read
                          ? response(use("file", "read_file", Map.of("path", "a.md")), "tool_calls")
                          : answer("来自输入"));
            });
    Map<String, Object> arguments =
        Map.of(
            "assignments",
            List.of(Map.of("goal", "核对文件", "context", "单独资料"), Map.of("goal", "整理输入")));
    JsonNode results = invoke(tool, "review", arguments);
    assertThat(results.get(0).path("summary").asString()).isEqualTo("核实 ALPHA-119");
    assertThat(results.get(1).path("summary").asString()).isEqualTo("来自输入");
    assertThat(reports).hasSize(2);
    DesktopChildReport first = reports.get(results.get(0).path("id").asString());
    DesktopChildReport second = reports.get(results.get(1).path("id").asString());
    assertThat(first.ordinal()).isOne();
    assertThat(first.title()).isEqualTo("核对文件");
    assertThat(first.status()).isEqualTo("succeeded");
    assertThat(first.steps())
        .containsExactly(new Conversation.Step("read_file", "a.md", "completed"));
    assertThat(first.requests()).isEqualTo(2);
    assertThat(first.settled()).isEqualTo(2);
    assertThat(first.usage()).isEqualTo(new ModelTokenUsage(20, 10, 0));
    assertThat(second.requests()).isOne();
    assertThat(second.settled()).isOne();
    assertThat(second.steps()).isEmpty();
    verify(run).meter(3, 3, new ModelTokenUsage(30, 15, 0));
    assertThat(JsonUtils.toJson(reports)).doesNotContain("单独资料", "ALPHA-119", "仅父对话可见");
    assertThat(invoke(tool, "review", arguments)).isEqualTo(results);
    assertThatThrownBy(() -> invoke(tool, "review", assignment("改写分工")))
        .isInstanceOfSatisfying(
            BusinessException.class,
            ex -> assertThat(ex.getCode()).isEqualTo(ErrorCode.OPERATION_CONFLICT));
    verify(provider, times(3)).stream(anyList(), any(), any());

    // 子任务读过同一文件，父任务仍必须先读才能编辑。
    AgentTool edit =
        new WorkspaceTools(project, () -> true, request -> true, false)
            .tools().stream()
                .filter(item -> item.getName().equals("edit_file"))
                .findFirst()
                .orElseThrow();
    assertThat(
            invoke(
                    edit,
                    "edit",
                    Map.of("path", "a.md", "old_string", "ALPHA-119", "new_string", "BETA"))
                .path("code")
                .asString())
        .isEqualTo("read_required");
    assertThat(Files.readString(project.resolve("a.md"))).isEqualTo("ALPHA-119");
  }

  @ParameterizedTest
  @ValueSource(booleans = {false, true})
  void stoppingOneLiveAssignmentKeepsSiblingAnswerEvenWhenStopReportFails(boolean failStopReport)
      throws Exception {
    AtomicReference<Consumer<String>> stopOne = new AtomicReference<>();
    doAnswer(
            call -> {
              stopOne.set(call.getArgument(0));
              return null;
            })
        .when(run)
        .setChildStopper(any());
    CountDownLatch started = new CountDownLatch(1);
    CountDownLatch cancelled = new CountDownLatch(1);
    when(provider.stream(anyList(), any(), any()))
        .thenAnswer(
            inv -> {
              List<Msg> messages = inv.getArgument(0);
              if (messages.getLast().getTextContent().contains("待停止")) {
                return Flux.<ChatResponse>never()
                    .doOnSubscribe(s -> started.countDown())
                    .doOnCancel(cancelled::countDown);
              }
              return answer("保留这份结论");
            });
    Map<String, Object> input =
        Map.of("assignments", List.of(Map.of("goal", "待停止的分工"), Map.of("goal", "另一份分工")));
    AgentTool delegate =
        DesktopDelegation.tool(
            run,
            models,
            snapshot,
            selected,
            null,
            report -> {
              reports.put(report.childId(), report);
              if (failStopReport && "cancelled".equals(report.status())) {
                throw new DesktopFailure(DesktopFailure.STORAGE);
              }
            });
    var future = delegate.callAsync(call("batch", "delegate_tasks", input)).toFuture();
    assertThat(started.await(5, TimeUnit.SECONDS)).isTrue();
    String id =
        reports.values().stream()
            .filter(child -> child.ordinal() == 1)
            .findFirst()
            .orElseThrow()
            .childId();
    assertThatThrownBy(() -> stopOne.get().accept("unrelated")).isInstanceOf(DesktopFailure.class);
    if (failStopReport) {
      assertThatThrownBy(() -> stopOne.get().accept(id))
          .isInstanceOf(DesktopFailure.class)
          .hasMessage(DesktopFailure.STORAGE);
    } else {
      stopOne.get().accept(id);
    }
    assertThat(cancelled.await(5, TimeUnit.SECONDS)).isTrue();
    JsonNode result = JsonUtils.sharedMapper().readTree(text(future.get(5, TimeUnit.SECONDS)));
    assertThat(result.get(0).get("status").asString()).isEqualTo("cancelled");
    assertThat(result.get(1).get("summary").asString()).isEqualTo("保留这份结论");
    assertThat(reports.get(id).settled()).isZero();
    assertThat(reports.get(id).usage()).isNull();
    assertThat(reports.get(id).errorCode()).isEqualTo("cancelled_by_user");
    assertThat(reports.get(result.get(1).get("id").asString()).settled()).isOne();
    assertThatThrownBy(() -> stopOne.get().accept(id)).isInstanceOf(DesktopFailure.class);
  }

  @Test
  void lateProgressCannotUndoStopOrOverwriteAConfirmedReceipt() {
    var input = new Conversation.Input("op", "停止一个分工", "openai", "gpt-6.2-sol", "read");
    var conversation =
        new Conversation(Conversation.VERSION, "chat", null, 0, List.of()).admit(input);
    DesktopStore store = mock(DesktopStore.class);
    List<DesktopChildReport> events = new ArrayList<>();
    var parent =
        new LocalRun(
            conversation, store, frame -> events.add((DesktopChildReport) frame.get("child")));
    var reading =
        DesktopChildReport.builder()
            .childId("child")
            .ordinal(1)
            .title("核对")
            .status("running")
            .requests(1)
            .steps(List.of(new Conversation.Step("read_file", "note.md", "running")))
            .build();
    var stopped = reading.close().toBuilder().errorCode("cancelled_by_user").build();
    var settled = stopped.toBuilder().settled(1).usage(new ModelTokenUsage(10, 5, 0)).build();
    parent.child(reading);
    parent.child(stopped);
    parent.child(reading);
    parent.child(settled);
    parent.child(stopped);
    parent.child(settled.toBuilder().status("succeeded").errorCode(null).build());
    assertThat(events).containsExactly(reading, stopped, settled);
    verify(store, times(3)).save(any());
    assertThat(parent.view().get("children")).isEqualTo(List.of(settled));
  }

  @Test
  void revokedWorkspaceNeverRebindsAndTextOnlyTaskCancelsProviderWithoutInventingUsage()
      throws Exception {
    AgentTool bound = tool(grant);
    Files.move(project, temp.resolve("original"));
    Files.createDirectory(project);
    Files.writeString(project.resolve("a.md"), "被替换的内容");
    JsonNode rejected = invoke(bound, "changed", assignment("核对文件"));
    assertThat(rejected.get(0).path("status").asString()).isEqualTo("failed");
    verify(provider, never()).stream(anyList(), any(), any());
    CountDownLatch started = new CountDownLatch(1);
    CountDownLatch cancelled = new CountDownLatch(1);
    when(provider.stream(anyList(), any(), any()))
        .thenAnswer(
            inv -> {
              List<ToolSchema> schemas = inv.getArgument(1);
              assertThat(schemas).isNullOrEmpty();
              return Flux.<ChatResponse>never()
                  .doOnSubscribe(s -> started.countDown())
                  .doOnCancel(cancelled::countDown);
            });
    var future =
        tool(null).callAsync(call("wait", "delegate_tasks", assignment("仅凭输入分析"))).toFuture();
    assertThat(started.await(5, TimeUnit.SECONDS)).isTrue();
    stop.tryEmitEmpty();
    assertThatThrownBy(future::join).isInstanceOf(CancellationException.class);
    assertThat(cancelled.await(5, TimeUnit.SECONDS)).isTrue();
    assertThat(reports.values())
        .anySatisfy(
            report -> {
              assertThat(report.status()).isEqualTo("cancelled");
              assertThat(report.usage()).isNull();
              assertThat(report.requests()).isOne();
              assertThat(report.settled()).isZero();
            });
  }

  @Test
  void concurrentChildrenAndAutomaticCompactionLeaveOneRealRequestForParent() {
    int remaining = models.remaining(lease).modelRequests();
    for (int i = 0; i < remaining - 2; i++) {
      models.reserveModel(lease, "used-" + i, LocalModels.OPTIONS.maxOutputTokens());
    }
    when(provider.stream(anyList(), any(), any())).thenAnswer(ignored -> answer("收到"));
    JsonNode result =
        invoke(
            tool(null),
            "limited",
            Map.of("assignments", List.of(Map.of("goal", "左"), Map.of("goal", "右"))));
    assertThat(
            List.of(
                result.get(0).path("status").asString(), result.get(1).path("status").asString()))
        .containsExactlyInAnyOrder("succeeded", "failed");
    assertThat(result.toString()).contains("budget_exhausted");
    assertThat(reports.values())
        .extracting(DesktopChildReport::errorCode)
        .contains("budget_exhausted");
    assertThat(models.remaining(lease).modelRequests()).isOne();

    var summary = spy(selected.forCompaction());
    var middleware =
        new ContextCompactionMiddleware(
            summary,
            null,
            lease,
            () ->
                new ModelWindowSpec(
                    "custom", new ModelExecutionOptions(null, 4096, 180, "explicit", 8192)),
            () -> true,
            Schedulers.immediate(),
            AgentTracer.noop());
    List<Msg> turns =
        IntStream.range(0, 6)
            .mapToObj(
                i ->
                    Msg.builder()
                        .role(MsgRole.USER)
                        .textContent("轮次 " + i + "上下文文本内容".repeat(450))
                        .build())
            .toList();
    middleware
        .onReasoning(
            null,
            RuntimeContext.empty(),
            new ReasoningInput(turns, List.of(), null),
            input -> selected.stream(input.messages(), List.of(), null).thenMany(Flux.empty()))
        .blockLast(Duration.ofSeconds(10));
    verify(summary).stream(anyList(), any(), any());
    verify(provider, times(2)).stream(anyList(), any(), any());
    assertThat(models.remaining(lease).modelRequests()).isZero();
    assertThatThrownBy(
            () -> models.reserveModel(lease, "extra-parent", LocalModels.OPTIONS.maxOutputTokens()))
        .isInstanceOfSatisfying(BusinessException.class, DesktopDelegationTest::assertBudget);
  }

  @Test
  void parentAndChildShareToolQuotaAndNeverReadTheDeniedFile() throws Exception {
    Files.writeString(project.resolve("a.md"), "允许读取的样本");
    Files.writeString(project.resolve("b.md"), "耗尽后不应出现");
    for (int i = 0; i < 79; i++) {
      models.reserveTool(lease, "read_file", "parent-" + i, "hash", false, false);
    }
    AtomicInteger calls = new AtomicInteger();
    List<String> received = new ArrayList<>();
    when(provider.stream(anyList(), any(), any()))
        .thenAnswer(
            inv -> {
              List<Msg> messages = inv.getArgument(0);
              int index = calls.incrementAndGet();
              if (index == 1) {
                return response(use("first", "read_file", Map.of("path", "a.md")), "tool_calls");
              }
              ToolResultBlock output = (ToolResultBlock) messages.getLast().getContent().getFirst();
              received.add(text(output));
              if (index == 2) {
                return response(use("over", "read_file", Map.of("path", "b.md")), "tool_calls");
              }
              return answer("不能将不完整的结果标为成功");
            });
    JsonNode result = invoke(tool(grant), "review", assignment("依次核对两份材料")).get(0);
    assertThat(received.getFirst()).contains("允许读取的样本");
    assertThat(received).noneMatch(text -> text.contains("耗尽后不应出现"));
    assertThat(result.path("status").asString()).isEqualTo("failed");
    assertThat(result.path("errorCode").asString()).isEqualTo("budget_exhausted");
    DesktopChildReport report = reports.get(result.path("id").asString());
    assertThat(report.errorCode()).isEqualTo("budget_exhausted");
    assertThat(report.steps())
        .containsExactly(
            new Conversation.Step("read_file", "a.md", "completed"),
            new Conversation.Step("read_file", "b.md", "failed"));
    // 未准入的调用号不入账，同号再次检查仍应指向预算，而不是重复调用。
    for (int i = 0; i < 2; i++) {
      assertThatThrownBy(
              () -> models.reserveTool(lease, "read_file", "extra", "hash", false, false))
          .isInstanceOfSatisfying(BusinessException.class, DesktopDelegationTest::assertBudget);
    }
  }

  private static void assertBudget(BusinessException failure) {
    assertThat(failure.getCode()).isEqualTo(ErrorCode.AGENT_BUDGET_EXHAUSTED);
    assertThat(DesktopFailure.modelError(new IllegalStateException("request 401", failure)))
        .isEqualTo("budget_exhausted");
  }

  private AgentTool tool(Conversation.Grant root) {
    return DesktopDelegation.tool(
        run, models, snapshot, selected, root, child -> reports.put(child.childId(), child));
  }

  private static Map<String, Object> assignment(String goal) {
    return Map.of("assignments", List.of(Map.of("goal", goal)));
  }

  private static ToolUseBlock use(String id, String name, Map<String, Object> input) {
    return ToolUseBlock.builder()
        .id(id)
        .name(name)
        .input(input)
        .content(JsonUtils.toJson(input))
        .build();
  }

  private static ToolCallParam call(String id, String name, Map<String, Object> input) {
    return ToolCallParam.builder().toolUseBlock(use(id, name, input)).input(input).build();
  }

  private static JsonNode invoke(AgentTool tool, String id, Map<String, Object> input) {
    return JsonUtils.sharedMapper()
        .readTree(
            text(tool.callAsync(call(id, tool.getName(), input)).block(Duration.ofSeconds(10)))
                .replaceFirst("^Error: ", ""));
  }

  private static String text(ToolResultBlock block) {
    return ((TextBlock) block.getOutput().getFirst()).getText();
  }

  private static Flux<ChatResponse> answer(String text) {
    return response(TextBlock.builder().text(text).build(), "stop");
  }

  private static Flux<ChatResponse> response(ContentBlock content, String finish) {
    ChatUsage usage = ChatUsage.builder().inputTokens(10).outputTokens(5).cachedTokens(0).build();
    return Flux.just(
        ChatResponse.builder().content(List.of(content)).usage(usage).finishReason(finish).build());
  }
}
