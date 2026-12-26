package com.donts.backend.desktop;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.Mockito.*;

import com.donts.backend.agent.infrastructure.engine.delegation.ParentRequestReservedException;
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
import org.junit.jupiter.api.Test;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Sinks;
import tools.jackson.databind.JsonNode;

/** 同一个本机协议、框架数据库与真实文件访问，模型网络替身用来控制交错顺序。 */
class DesktopDelegationTest extends DesktopScenario {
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
              if (text.contains("后台只读任务已完成")) {
                assertThat(names).isEmpty();
                assertThat(text).contains("原问题", "子结果 42");
                reports.incrementAndGet();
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
      var report = client.event("report");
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
      assertThat(history.at("/1/settled").asInt()).isEqualTo(5);
      assertThat(history.at("/1/requests").asInt()).isEqualTo(6);
      assertThat(history.at("/1/usage/inputTokens").asInt()).isEqualTo(50);
      assertThat(history.toString()).doesNotContain("请补充来源", "jobId", "wakeId", "证据 42");
    }
    try (Client client = new Client(profile)) {
      JsonNode saved = client.get();
      assertThat(saved.toString()).containsOnlyOnce(reportId);
      assertThat(client.ok("send", input).path("taskId").asString()).isNotEmpty();
      assertThat(client.get().get("messages").size()).isEqualTo(5);
      assertThat(reports.get()).isOne();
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
    var params = send("原问题", "read");
    String task;
    try (Client initial = new Client(profile)) {
      task = initial.ok("send", params).path("taskId").asString();
      assertThat(first.await(10, TimeUnit.SECONDS)).isTrue();
    }
    try (Client client = new Client(profile)) {
      var parked = client.get();
      assertThat(parked.path("resumable").asBoolean()).isTrue();
      assertThat(parked.path("taskId").asString()).isEqualTo(task);
      var wrong = new HashMap<>(params);
      wrong.put("workspaceIdentity", "已替换");
      client.error("resume", wrong, "workspace_mismatch");
      wrong.put("workspaceIdentity", identity);
      wrong.put("model", "different-model");
      client.error("resume", wrong, "model_auth");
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
            .doesNotContain(SECRET);
      }
    }
  }

  @Test
  void resumedChildrenAndCompactionCannotSpendLastParentRequestOrResetToolQuota() throws Exception {
    try (var files = new ConversationFiles(profile)) {
      var input = new Conversation.Input("operation", "问题", "openai", MODEL_NAME, "read");
      var admitted =
          new Conversation(
                  1, id, new Conversation.Grant(project.toString(), identity), 0, List.of())
              .admit(input);
      admitted =
          admitted.update(
              admitted.last().toBuilder().requests(22).settled(21).toolCount(79).build());
      files.admit(admitted);
      var run = new LocalRun(admitted, files, message -> {});
      var task =
          new DesktopEngine(access -> factory)
              .bind(run, admitted, SECRET, new DesktopMemory(files), null);
      var ledger = task.models();
      ledger.reserveTool(run.lease(), "read_file", "first", "hash", false, false);
      ledger.reserveDelegatedModel(run.lease(), "child-1", 8192);
      assertThatThrownBy(
              () -> ledger.reserveTool(run.lease(), "read_file", "next", "hash", false, false))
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
