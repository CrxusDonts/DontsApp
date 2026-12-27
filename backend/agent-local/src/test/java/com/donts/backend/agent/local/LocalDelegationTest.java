package com.donts.backend.agent.local;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.Mockito.*;
import static org.mockito.Mockito.verify;

import com.donts.backend.agent.application.task.ParentRequestReservedException;
import com.donts.backend.agent.local.workspace.WorkspaceTools.CommandMode;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.message.Msg;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.ToolSchema;
import java.nio.file.Files;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Sinks;
import tools.jackson.databind.JsonNode;

/** 同一个本机协议、框架数据库与真实文件访问，模型网络替身用来控制交错顺序。 */
class LocalDelegationTest extends LocalScenario {
  @Test
  void blockedParentStopsTheLiveReaderBeforeAnotherQuestion() throws Exception {
    Sinks.Empty<Void> reading = Sinks.empty();
    CountDownLatch stopped = new CountDownLatch(1);
    AtomicInteger parent = new AtomicInteger();
    when(model.stream(anyList(), any(), any()))
        .thenAnswer(
            invocation -> {
              List<ToolSchema> tools = invocation.getArgument(1);
              if (tools.stream().noneMatch(tool -> "delegate_tasks".equals(tool.getName()))) {
                return Flux.<ChatResponse>never()
                    .doOnSubscribe(ignored -> reading.tryEmitEmpty())
                    .doOnCancel(stopped::countDown);
              }
              if (parent.incrementAndGet() == 1) {
                return call(
                    "delegate_tasks", Map.of("assignments", List.of(Map.of("goal", "核对材料"))));
              }
              List<Msg> messages = invocation.getArgument(0);
              if (JsonUtils.toJson(messages).contains("另一个问题")) {
                return answer("可以继续");
              }
              // 确保 Worker 已订阅，主答才因模型故障受阻。
              return reading.asMono().thenMany(Flux.error(new IllegalArgumentException("failed")));
            });
    try (Client client = new Client(profile)) {
      String task = client.ok("send", send("分工核对", "read")).path("taskId").asString();
      JsonNode blocked = client.event("done");
      assertThat(blocked.path("taskId").asString()).isEqualTo(task);
      assertThat(blocked.path("status").asString()).isEqualTo("failed");
      assertThat(blocked.at("/children/0/status").asString()).isEqualTo("cancelled");
      assertThat(blocked.at("/children/0/requests").asInt()).isOne();
      assertThat(blocked.at("/children/0/settled").asInt()).isZero();
      assertThat(stopped.await(7, TimeUnit.SECONDS)).as("后台模型订阅已取消").isTrue();
      String next = client.ok("send", send("另一个问题", "read")).path("taskId").asString();
      JsonNode done = client.event("done");
      assertThat(done.path("taskId").asString()).isEqualTo(next);
      assertThat(done.path("text").asString()).isEqualTo("可以继续");
      JsonNode saved = client.get();
      assertThat(saved.path("messages").size()).isEqualTo(4);
      assertThat(saved.path("children").size()).isZero();
      assertThat(saved.at("/messages/1/children/0/requests").asInt()).isOne();
      assertThat(client.frames).noneMatch(event -> "wake".equals(event.path("event").asString()));
    }
  }

  @Test
  void aFinishedReaderReturnsEvidenceOnlyInTheScheduledContinuation() throws Exception {
    String proof = "原始凭据 RD-314";
    Sinks.Empty<Void> retry = Sinks.empty();
    var beforeWake = new AtomicReference<String>();
    var afterWake = new AtomicReference<String>();
    var parents = new AtomicInteger();
    var readers = new AtomicInteger();
    when(model.stream(anyList(), any(), any()))
        .thenAnswer(
            invocation -> {
              List<ToolSchema> tools = invocation.getArgument(1);
              if (tools.stream().noneMatch(tool -> "delegate_tasks".equals(tool.getName()))) {
                readers.incrementAndGet();
                return answer(proof);
              }
              List<Msg> messages = invocation.getArgument(0);
              return switch (parents.incrementAndGet()) {
                case 1 ->
                    call("delegate_tasks", Map.of("assignments", List.of(Map.of("goal", "核对凭据"))));
                case 2 ->
                    retry
                        .asMono()
                        .thenMany(
                            call(
                                "delegate_tasks",
                                Map.of("assignments", List.of(Map.of("goal", " 核对凭据 ")))));
                case 3 -> {
                  beforeWake.set(JsonUtils.toJson(messages));
                  yield answer("已受理");
                }
                default -> {
                  afterWake.set(JsonUtils.toJson(messages));
                  yield answer("已核实");
                }
              };
            });
    try (Client client = new Client(profile)) {
      String task = client.ok("send", send("核对原始材料", "read")).path("taskId").asString();
      // Worker 已成功，但主任务仍在执行第一轮。让它用另一调用号追问同一项。
      JsonNode reader;
      do {
        reader = client.event("child").path("child");
      } while (!reader.path("reporting").asBoolean());
      assertThat(reader.path("status").asString()).isEqualTo("succeeded");
      retry.tryEmitEmpty();
      assertThat(client.event("done").path("text").asString()).isEqualTo("已受理");
      assertThat(client.event("wake").path("taskId").asString()).isEqualTo(task);
      var done = client.event("done");
      assertThat(done.path("text").asString()).isEqualTo("已核实");
      assertThat(done.path("requests").asInt()).isEqualTo(5);
      assertThat(beforeWake.get()).contains("reporting").doesNotContain(proof, "本回合由运行时唤醒");
      assertThat(afterWake.get()).contains("后台分工完成通知", "本回合由运行时唤醒").containsOnlyOnce(proof);
      assertThat(readers.get()).isOne();
      assertThat(client.get().path("messages").size()).isEqualTo(3);
    }
  }

  @Test
  void steeringOneReaderAndCancellingAnotherSurviveMainReplyAndNewMessage() throws Exception {
    Files.writeString(project.resolve("a.md"), "证据 42");
    Sinks.Empty<Void> release = Sinks.empty();
    CountDownLatch reading = new CountDownLatch(2);
    CountDownLatch stopped = new CountDownLatch(1);
    AtomicInteger parent = new AtomicInteger();
    AtomicInteger child = new AtomicInteger();
    AtomicInteger reports = new AtomicInteger();
    when(model.stream(anyList(), any(), any()))
        .thenAnswer(
            invocation -> {
              List<Msg> messages = invocation.getArgument(0);
              List<ToolSchema> tools = invocation.getArgument(1);
              String text = JsonUtils.toJson(messages);
              List<String> names = tools.stream().map(ToolSchema::getName).toList();
              if (continuation(messages)) {
                assertThat(names).contains("delegate_tasks");
                assertThat(text).contains("原问题", "子结果 42");
                assertThat(text).doesNotContain("仍可继续对话", "可以继续吗");
                if (reports.incrementAndGet() == 1) {
                  return call("write_file", Map.of("path", "report.md", "content", "核对结果为 42"));
                }
                return answer("核对结果为 42");
              }
              if (text.contains("原问题")) {
                return switch (parent.incrementAndGet()) {
                  case 1 ->
                      call(
                          "delegate_tasks",
                          Map.of(
                              "assignments",
                              List.of(Map.of("goal", "核对项目文件"), Map.of("goal", "停止此项"))));
                  case 2 -> answer("已开始核对");
                  default -> answer("仍可继续对话");
                };
              }
              assertThat(names)
                  .containsExactlyInAnyOrder("list_files", "read_file", "search_files");
              assertThat(text).doesNotContain("私有内容");
              if (text.contains("停止此项")) {
                return Flux.<ChatResponse>never()
                    .doOnSubscribe(s -> reading.countDown())
                    .doOnCancel(stopped::countDown);
              }
              if (child.incrementAndGet() == 1) {
                return release
                    .asMono()
                    .thenMany(call("read_file", Map.of("path", "a.md")))
                    .doOnSubscribe(s -> reading.countDown());
              }
              assertThat(text).contains("证据 42").containsOnlyOnce("请补充来源");
              return answer("子结果 42");
            });
    Map<String, Object> input = send("原问题和私有内容", "edit");
    String reportId;
    try (Client client = new Client(profile)) {
      String original = client.ok("send", input).path("taskId").asString();
      JsonNode answer = client.event("done");
      assertThat(answer.at("/status").asString()).as(answer.toString()).isEqualTo("completed");
      assertThat(reading.await(9, TimeUnit.SECONDS)).isTrue();
      var children = client.get().path("children");
      assertThat(children.size()).isEqualTo(2);
      String reader = children.at("/0/childId").asString();
      String cancel = children.at("/1/childId").asString();
      String other = client.ok("send", send("可以继续吗", "read")).path("taskId").asString();
      assertThat(client.event("done").get("taskId").asString()).isEqualTo(other);
      client.error("delete", ref(), "busy");
      var instruction =
          new HashMap<String, Object>(
              Map.of(
                  "conversationId",
                  id,
                  "taskId",
                  original,
                  "childId",
                  reader,
                  "operationId",
                  UUID.randomUUID().toString(),
                  "content",
                  "请补充来源"));
      client.ok("steerChild", instruction);
      client.ok("steerChild", instruction);
      instruction.put("content", "替换原指令");
      client.error("steerChild", instruction, "operation_conflict");
      instruction.put("taskId", other);
      client.error("steerChild", instruction, "child_expired");
      client.ok("cancelChild", Map.of("conversationId", id, "taskId", original, "childId", cancel));
      assertThat(stopped.await(8, TimeUnit.SECONDS)).isTrue();
      release.tryEmitEmpty();
      var wake = client.event("wake");
      var preview = client.event("approval");
      assertThat(preview.at("/path").asString()).isEqualTo("report.md");
      assertThat(preview.at("/operationId")).isEqualTo(wake.at("/operationId"));
      assertThat(Files.exists(project.resolve("report.md"))).isFalse();
      var approval = new HashMap<>(decision(preview.path("approvalId").asString(), true));
      approval.put("taskId", original);
      approval.put("operationId", input.get("operationId"));
      client.error("decide", approval, "approval_expired");
      client.error("cancel", approval, "approval_expired");
      approval.put("operationId", wake.path("operationId").asString());
      client.ok("decide", approval);
      var report = client.event("done");
      assertThat(project.resolve("report.md")).hasContent("核对结果为 42");
      client.error("decide", approval, "approval_expired");
      assertThat(report.get("operationId")).isEqualTo(wake.get("operationId"));
      assertThat(report.path("text").asString()).isEqualTo("核对结果为 42");
      assertThat(report.path("taskId").asString()).isEqualTo(original);
      reportId = report.get("operationId").asString();
      var history = client.get().get("messages");
      assertThat(history.size()).isEqualTo(5);
      assertThat(history.at("/3/text").asString()).isEqualTo("仍可继续对话");
      assertThat(history.at("/4/role").asString()).isEqualTo("assistant");
      assertThat(history.at("/1/children/1/status").asString()).isEqualTo("cancelled");
      assertThat(history.at("/1/children/0/steps/0/path").asString()).isEqualTo("a.md");
      assertThat(history.at("/1/children/0/settled").asInt()).isEqualTo(2);
      assertThat(history.at("/4/settled").asInt()).isEqualTo(6);
      assertThat(history.at("/4/requests").asInt()).isEqualTo(7);
      assertThat(history.at("/4/usage/inputTokens").asInt()).isEqualTo(60);
      assertThat(history.toString()).doesNotContain("请补充来源", "jobId", "wakeId", "证据 42");
    }
    try (Client client = new Client(profile)) {
      JsonNode saved = client.get();
      assertThat(saved.toString()).containsOnlyOnce(reportId);
      assertThat(client.ok("send", input).path("taskId").asString()).isNotEmpty();
      assertThat(client.get().get("messages").size()).isEqualTo(5);
      assertThat(reports.get()).isEqualTo(2);
      client.ok("delete", ref());
      assertThat(profile.resolve(id + ".durable")).doesNotExist();
    }
    assertThat(parent.get()).isEqualTo(3);
    assertThat(child.get()).isEqualTo(2);
  }

  @Test
  void reauthorizingAfterDisconnectKeepsOriginalParentBudgetAndGrant() throws Exception {
    CountDownLatch first = new CountDownLatch(1);
    AtomicInteger attempt = new AtomicInteger();
    when(model.stream(anyList(), any(), any()))
        .thenAnswer(
            invocation -> {
              if (attempt.incrementAndGet() == 1) {
                return Flux.<ChatResponse>never().doOnSubscribe(s -> first.countDown());
              }
              return answer("已恢复原问题");
            });
    var params = new HashMap<>(send("原问题", "read"));
    String token = "bearer-" + UUID.randomUUID();
    params.put(
        "mcp",
        Map.of(
            "endpoint",
            "https://mcp.example.org/reviews",
            "token",
            token,
            "readTools",
            List.of("lookup_ticket")));
    String task;
    try (Client initial = new Client(profile)) {
      task = initial.ok("send", params).path("taskId").asString();
      assertThat(first.await(10, TimeUnit.SECONDS)).isTrue();
    }
    try (Client client = new Client(profile)) {
      var parked = client.get();
      assertThat(parked.path("resumable").asBoolean()).isTrue();
      assertThat(parked.path("taskId").asString()).isEqualTo(task);
      assertThat(parked.path("requiresMcp").asBoolean()).isTrue();
      var wrong = new HashMap<>(params);
      wrong.put("workspaceIdentity", "已替换");
      client.error("resume", wrong, "workspace_mismatch");
      wrong.put("workspaceIdentity", identity);
      wrong.put("model", GEMINI);
      client.error("resume", wrong, "model_changed");
      wrong.put("model", GPT);
      wrong.remove("mcp");
      client.error("resume", wrong, "mcp_changed");
      wrong.put(
          "mcp",
          Map.of(
              "endpoint",
              "https://mcp.example.org/other",
              "token",
              token,
              "readTools",
              List.of("lookup_ticket")));
      client.error("resume", wrong, "mcp_changed");
      assertThat(attempt.get()).isOne();
      assertThat(client.ok("resume", params).at("/taskIds/0").asString()).isEqualTo(task);
      var done = client.event("done");
      assertThat(done.path("status").asString()).as(done.toString()).isEqualTo("completed");
      assertThat(done.path("requests").asInt()).isEqualTo(2);
      assertThat(done.path("settled").asInt()).isOne();
      assertThat(client.get().get("messages").size()).isEqualTo(2);
      assertThat(attempt.get()).isEqualTo(2);
    }
    try (var entries = Files.walk(profile)) {
      for (var file : entries.filter(Files::isRegularFile).toList()) {
        assertThat(
                new String(Files.readAllBytes(file), java.nio.charset.StandardCharsets.ISO_8859_1))
            .doesNotContain(SECRET, token);
      }
    }
  }

  private Conversation twoTargetConversation(String conversationId) {
    var grant = new Conversation.Grant(project.toString(), identity);
    var base = Conversation.empty(conversationId, grant);
    var original =
        Conversation.Input.builder()
            .operationId(UUID.randomUUID().toString())
            .text("第一个任务")
            .model(GPT)
            .access("read")
            .build();
    var second =
        Conversation.Input.builder()
            .operationId(UUID.randomUUID().toString())
            .text("独立新问题")
            .model(GEMINI)
            .access("read")
            .build();
    var initial = base.admit(original);
    var first = initial.last();
    var waiting =
        LocalChildReport.builder()
            .taskId(first.taskId())
            .ordinal(1)
            .childId(UUID.randomUUID().toString())
            .title("已完成")
            .steps(List.of())
            .callId("batch")
            .fingerprint("synthetic")
            .status("succeeded")
            .wakeId("awaiting")
            .build();
    var active =
        waiting.toBuilder()
            .childId(UUID.randomUUID().toString())
            .ordinal(2)
            .title("尚未开始")
            .status("running")
            .wakeId(null)
            .build();
    return initial
        .update(
            first.toBuilder()
                .status("completed")
                .answer("两项已派发")
                .children(List.of(waiting, active))
                .build())
        .admit(second);
  }

  @Test
  void partiallyAuthorizedSessionsLeaveTheExecutionSlotsFree() throws Exception {
    List<String> waiting =
        java.util.stream.Stream.generate(() -> UUID.randomUUID().toString()).limit(4).toList();
    try (var files = new SqliteConversations(profile)) {
      waiting.forEach(name -> files.admit(twoTargetConversation(name)));
    }
    when(model.stream(anyList(), any(), any())).thenReturn(answer("可以正常执行"));
    try (Client client = new Client(profile)) {
      for (String name : waiting) {
        var auth = new HashMap<>(send("恢复", "read"));
        auth.put("conversationId", name);
        auth.keySet().removeAll(List.of("text", "access", "operationId"));
        var pending = client.ok("resume", auth);
        assertThat(pending.at("/resumeModel/version").asString()).isEqualTo(GEMINI.version());
        assertThat(pending.path("resumable").asBoolean()).isTrue();
      }
      client.ok("send", send("独立问题", "read"));
      var reply = client.event("done");
      assertThat(reply.path("conversationId").asString()).isEqualTo(id);
      assertThat(reply.path("text").asString()).isEqualTo("可以正常执行");
    }
    verify(model).stream(anyList(), any(), any());
  }

  @Test
  void stoppedBeforeReauthorizationCannotWakeOrSpendAcrossTwoTargets() throws Exception {
    var history = twoTargetConversation(id);
    var first = history.turns().getFirst();
    var waiting = first.children().getFirst();
    try (var files = new SqliteConversations(profile)) {
      files.admit(history);
    }
    try (Client client = new Client(profile)) {
      var cold = client.get();
      assertThat(cold.path("resumable").asBoolean()).isTrue();
      assertThat(cold.at("/resumeModel/version").asString()).isEqualTo(GPT.version());
      assertThat(cold.at("/model/version").asString()).isEqualTo(GEMINI.version());
      assertThat(client.ok("list", Map.of()).at("/conversations/0/model/version").asString())
          .isEqualTo(GEMINI.version());
      var child =
          Map.<String, Object>of(
              "conversationId", id, "taskId", first.taskId(), "childId", waiting.childId());
      var next = client.ok("cancelChild", child);
      assertThat(next.at("/resumeModel/version").asString()).isEqualTo(GPT.version());
      assertThat(client.event("child").at("/child/reporting").asBoolean()).isFalse();
      var firstStop =
          Map.<String, Object>of(
              "conversationId", id, "taskId", first.taskId(), "operationId", first.operation());
      var other = client.ok("cancel", firstStop);
      assertThat(other.at("/resumeModel/version").asString()).isEqualTo(GEMINI.version());
      assertThat(client.event("child").at("/child/status").asString()).isEqualTo("cancelled");
      client.error("cancel", firstStop, "approval_expired");
      var last =
          client.ok(
              "cancel",
              Map.of(
                  "conversationId",
                  id,
                  "taskId",
                  history.last().taskId(),
                  "operationId",
                  history.last().operation()));
      assertThat(last.path("taskIds").isEmpty()).isTrue();
      assertThat(client.event("done").path("status").asString()).isEqualTo("cancelled");
    }
    try (Client client = new Client(profile)) {
      var saved = client.get();
      assertThat(saved.has("resumable")).isFalse();
      assertThat(saved.at("/messages/1/text").asString()).isEqualTo("两项已派发");
      assertThat(saved.path("messages").size()).isEqualTo(4);
      assertThat(saved.path("children").size()).isZero();
      client.ok("delete", ref());
    }
    verifyNoInteractions(model);
  }

  @Test
  void resumedChildrenAndCompactionCannotSpendLastParentRequestOrResetToolQuota() throws Exception {
    try (var files = new SqliteConversations(profile)) {
      var input =
          Conversation.Input.builder()
              .operationId("operation")
              .text("问题")
              .model(GPT)
              .access("read")
              .build();
      var admitted =
          Conversation.empty(id, new Conversation.Grant(project.toString(), identity)).admit(input);
      admitted =
          admitted.update(
              admitted.last().toBuilder().requests(22).settled(21).toolCount(79).build());
      files.admit(admitted);
      var run =
          new LocalRun(
              new LocalJournal(files, message -> {}, admitted), admitted.last(), CommandMode.NONE);
      var task =
          new LocalEngine(access -> factory).bind(run, admitted, null, new LocalMemory(files));
      var ledger = task.models();
      ledger.reserveTool(run.lease(), "read_file", "first", "hash", false);
      ledger.reserveDelegatedModel(run.lease(), "child-1", 8192);
      assertThatThrownBy(() -> ledger.reserveTool(run.lease(), "read_file", "next", "hash", false))
          .isInstanceOf(BusinessException.class);
      assertThatThrownBy(() -> ledger.reserveDelegatedModel(run.lease(), "child-2", 8192))
          .isInstanceOf(ParentRequestReservedException.class);
      assertThat(ledger.remaining(run.lease()).modelRequests()).isOne();
      ledger.reserveModel(run.lease(), "main", 8192);
      var stored = files.require(id).last();
      assertThat(stored.requests()).isEqualTo(24);
      assertThat(stored.settled()).isEqualTo(21);
      assertThat(stored.toolCount()).isEqualTo(80);
    }
  }
}
