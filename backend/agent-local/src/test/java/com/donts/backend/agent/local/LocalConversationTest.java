package com.donts.backend.agent.local;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.Mockito.*;

import com.donts.backend.agent.local.workspace.WorkspaceRequest;
import com.donts.backend.agent.local.workspace.WorkspaceTools.CommandMode;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.message.Msg;
import io.agentscope.core.model.ToolSchema;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CancellationException;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import tools.jackson.databind.JsonNode;

/** 只在供应商处模拟模型响应。客户端、运行循环、文件工具、审批和重启均走真实边界。 */
class LocalConversationTest extends LocalScenario {
  @Test
  void replayAfterLostReceiptRestoresHistoryWithoutNewModelCallOrWorkspaceSwitch()
      throws Exception {
    Files.writeString(project.resolve("note.md"), "唯一代号是 蒲公英");
    List<List<Msg>> calls = new ArrayList<>();
    List<List<String>> tools = new ArrayList<>();
    when(model.stream(anyList(), any(), any()))
        .thenAnswer(
            invocation -> {
              calls.add(invocation.getArgument(0));
              List<ToolSchema> schemas = invocation.getArgument(1);
              tools.add(schemas.stream().map(ToolSchema::getName).toList());
              return switch (calls.size()) {
                case 1 -> call("read_file", Map.of("path", "note.md"));
                case 2 -> answer("蒲公英");
                default -> answer("还是蒲公英");
              };
            });
    Map<String, Object> params = send("读 note.md", "read");
    String task;
    try (Client client = new Client(profile)) {
      JsonNode capabilities = client.ok("capabilities", Map.of("workspace", project.toString()));
      assertThat(capabilities.path("workspaceIdentity").asString()).isEqualTo(identity);
      // 首次选中到首条消息受理之间，目录也可能被同名目录替换。
      Path picked = Files.move(project, temp.resolve("picked"));
      Files.createDirectory(project);
      client.error("send", params, "workspace_mismatch");
      assertThat(client.ok("list", Map.of()).path("conversations")).isEmpty();
      assertThat(calls).isEmpty();
      Files.move(project, temp.resolve("replacement"));
      Files.move(picked, project);
      task = client.ok("send", params).get("taskId").asString();
      JsonNode done = client.event("done");
      assertThat(done.get("taskId").asString()).isEqualTo(task);
      assertThat(done.at("/steps/0/tool").asString()).isEqualTo("read_file");
      assertThat(done.at("/steps/0/status").asString()).isEqualTo("completed");
      assertThat(done.at("/steps/0/path").asString()).isEqualTo("note.md");
      assertThat(client.get().at("/messages/1/steps")).isEqualTo(done.get("steps"));
      assertThat(done.get("status").asString()).isEqualTo("completed");
      assertThat(client.frames)
          .anySatisfy(frame -> assertThat(frame.toString()).contains("delta", "蒲公英"));
      assertThat(client.get().at("/messages/1/usage/inputTokens").asInt()).isEqualTo(20);
    }
    assertThat(Files.getPosixFilePermissions(profile))
        .isEqualTo(PosixFilePermissions.fromString("rwx------"));
    Path stored = profile.resolve("agent.db");
    assertThat(Files.getPosixFilePermissions(stored))
        .isEqualTo(PosixFilePermissions.fromString("rw-------"));
    assertThat(businessStorage()).doesNotContain(SECRET, "apiKey", "唯一代号是");
    try (Client reopened = new Client(profile)) {
      assertThat(reopened.ok("list", Map.of()).at("/conversations/0/id").asString()).isEqualTo(id);
      assertThat(reopened.ok("send", params).get("taskId").asString()).isEqualTo(task);
      assertThat(reopened.get().path("workspaceIdentity").asString()).isEqualTo(identity);
      assertThat(reopened.get().get("messages").size()).isEqualTo(2);
      Map<String, Object> changed = new HashMap<>(params);
      changed.put("text", "变更原来请求");
      reopened.error("send", changed, "operation_conflict");
      changed.put("workspace", temp.toString());
      reopened.error("send", changed, "workspace_mismatch");
      reopened.ok("send", send("刚才的代号？", "read"));
      assertThat(reopened.event("done").get("status").asString()).isEqualTo("completed");
      assertThat(reopened.get().at("/messages/3/text").asString()).isEqualTo("还是蒲公英");
      Files.move(project, temp.resolve("old"));
      Files.createDirectory(project);
      reopened.error("send", send("换同名目录", "read"), "workspace_mismatch");
      reopened.ok("delete", ref());
      reopened.error("get", ref(), "not_found");
    }
    assertThat(calls).hasSize(3);
    assertThat(JsonUtils.toJson(calls.get(1))).contains("唯一代号是 蒲公英");
    assertThat(JsonUtils.toJson(calls.get(2)))
        .contains("蒲公英", "刚才的代号")
        .doesNotContain("唯一代号是", SECRET);
    assertThat(tools)
        .allSatisfy(
            names ->
                assertThat(names)
                    .containsExactlyInAnyOrder(
                        "list_files",
                        "search_files",
                        "read_file",
                        "load_skill",
                        "tool_search",
                        "delegate_tasks"));
  }

  @Test
  void fileChangeWaitsForItsOwnApprovalAndDoesNotReplayAfterRestart() throws Exception {
    Path target = project.resolve("todo.txt");
    when(model.stream(anyList(), any(), any()))
        .thenReturn(
            call("write_file", Map.of("path", "todo.txt", "content", "领取材料")),
            answer("已创建"),
            call("read_file", Map.of("path", "todo.txt")),
            call("edit_file", Map.of("path", "todo.txt", "old_string", "领取", "new_string", "签收")),
            answer("已拒绝"));
    Map<String, Object> create = send("写入提醒", "edit");
    // 应用在没有签名 Shell 服务时也能按原有审批进行文件操作。
    try (Client client = new Client(profile, true)) {
      client.ok("send", create);
      JsonNode approval = client.event("approval");
      assertThat(approval.get("preview").asString()).contains("领取材料");
      assertThat(target).doesNotExist();
      assertThat(client.get().at("/approval/approvalId")).isEqualTo(approval.get("approvalId"));
      client.error("send", send("抢占", "edit"), "busy");
      client.error("delete", ref(), "busy");
      client.error("decide", decision(UUID.randomUUID().toString(), true), "approval_expired");
      Map<String, Object> approved = decision(approval.get("approvalId").asString(), true);
      client.ok("decide", approved);
      assertThat(client.event("done").get("status").asString()).isEqualTo("completed");
      client.error("decide", approved, "approval_expired");
      assertThat(target).hasContent("领取材料");
      assertThat(client.get().at("/messages/1/effects/0/status").asString()).isEqualTo("success");
    }
    try (Client client = new Client(profile)) {
      client.ok("send", create);
      client.ok("send", send("换成签收", "edit"));
      String decisionId = client.event("approval").get("approvalId").asString();
      client.ok("decide", decision(decisionId, false));
      client.event("done");
      assertThat(client.get().at("/messages/3/effects/0/state").asString()).isEqualTo("denied");
      assertThat(target).hasContent("领取材料");
    }
    verify(model, times(5)).stream(anyList(), any(), any());
  }

  @Test
  void compareSearchResultsWithDiscoveredInteractiveToolAndReopenTheAnswer() throws Exception {
    Files.writeString(project.resolve("counts.txt"), "分组总数 甲=15 乙=25");
    List<List<String>> visible = new ArrayList<>();
    when(model.stream(anyList(), any(), any()))
        .thenAnswer(
            invocation -> {
              List<ToolSchema> tools = invocation.getArgument(1);
              visible.add(tools.stream().map(ToolSchema::getName).toList());
              return switch (visible.size()) {
                case 1 -> call("search_files", Map.of("query", "分组总数"));
                case 2 -> call("load_skill", Map.of("name", "interactive-visual"));
                case 3 -> call("tool_search", Map.of("query", "show_interactive"));
                case 4 ->
                    call(
                        "show_interactive",
                        Map.of(
                            "title",
                            "分组总数",
                            "prompt",
                            "切换分组",
                            "unit",
                            "人",
                            "options",
                            List.of(group("甲", 15), group("乙", 25))));
                default -> answer("乙组比甲组多 10 人。");
              };
            });
    try (Client client = new Client(profile)) {
      client.ok("send", send("搜分组总数，用交互演示比较", "read"));
      JsonNode done = client.event("done");
      assertThat(done.get("status").asString()).isEqualTo("completed");
      assertThat(done.get("steps"))
          .extracting(x -> x.get("tool").asString())
          .containsExactly("search_files", "load_skill", "tool_search", "show_interactive");
      assertThat(done.get("steps"))
          .allSatisfy(x -> assertThat(x.get("status").asString()).isEqualTo("completed"));
      assertThat(done.get("effects")).isEmpty();
      assertThat(visible).hasSize(5);
      assertThat(visible.subList(0, 3))
          .allSatisfy(
              names ->
                  assertThat(names)
                      .contains("tool_search", "load_skill")
                      .doesNotContain("show_interactive", "mcp_call", "write_file"));
      assertThat(visible.get(3)).contains("show_interactive");
    }
    try (Client client = new Client(profile)) {
      JsonNode answer = client.get().at("/messages/1");
      assertThat(answer.path("text").asString())
          .contains("多 10 人", "dontsapp-interactive", "分组总数")
          .doesNotContain("SKILL.md");
      assertThat(answer.path("requests").asInt()).isEqualTo(5);
      assertThat(answer.path("settled").asInt()).isEqualTo(5);
    }
  }

  private static Map<String, Object> group(String name, int count) {
    return Map.of(
        "label",
        name,
        "summary",
        name + "组有" + count + "人",
        "reason",
        "按分组统计",
        "bars",
        List.of(Map.of("label", "总数", "value", count)));
  }

  @Test
  void cancelledWritesStayStoppedAndOnlyTheSameAccountCanResumePendingApproval() throws Exception {
    when(model.stream(anyList(), any(), any()))
        .thenAnswer(
            ignored -> call("write_file", Map.of("path", "cancelled.txt", "content", "不能写入")));
    String approval;
    try (Client client = new Client(profile)) {
      client.ok("send", send("准备第一个提案", "edit"));
      approval = client.event("approval").get("approvalId").asString();
      client.ok("cancel", ref());
      assertThat(client.event("done").get("status").asString()).isEqualTo("cancelled");
      client.ok("send", send("准备下一条", "edit"));
      client.event("approval");
      client.error("decide", decision(approval, true), "approval_expired");
    }
    try (Client other = new Client(temp.resolve("second-profile"))) {
      other.error("get", ref(), "not_found");
      assertThat(other.ok("list", Map.of()).path("conversations")).isEmpty();
    }
    try (Client reopened = new Client(profile)) {
      JsonNode summary = reopened.ok("list", Map.of()).at("/conversations/0");
      assertThat(summary.path("attention")).hasSize(1);
      assertThat(summary.at("/attention/0/kind").asString()).isEqualTo("approval");
      assertThat(summary.toString())
          .doesNotContain("messages", "effects", "approvalId", "preview", "不能写入", "operationId");
      JsonNode restored = reopened.get();
      assertThat(summary.at("/attention/0/taskId")).isEqualTo(restored.get("taskId"));
      assertThat(restored.get("status").asString()).isEqualTo("awaiting_approval");
      assertThat(restored.has("approval")).isFalse();
      assertThat(restored.path("resumable").asBoolean()).isTrue();
      reopened.ok(
          "cancel",
          Map.of(
              "conversationId",
              id,
              "taskId",
              restored.get("taskId").asString(),
              "operationId",
              restored.get("operationId").asString()));
      assertThat(reopened.get().path("status").asString()).isEqualTo("idle");
      assertThat(reopened.ok("list", Map.of()).at("/conversations/0").has("attention")).isFalse();
      assertThat(project.resolve("cancelled.txt")).doesNotExist();
    }
  }

  @Test
  void listFindsOlderBackgroundWorkAndNeverRepeatsARecordedDecision() throws Exception {
    var input =
        Conversation.Input.builder()
            .operationId(UUID.randomUUID().toString())
            .text("分头核对")
            .model(GPT)
            .access("edit")
            .build();
    Conversation conversation = Conversation.empty(id, null).admit(input);
    String first = conversation.last().taskId();
    var child =
        LocalChildReport.builder()
            .taskId(first)
            .childId(UUID.randomUUID().toString())
            .ordinal(1)
            .title("后台核对")
            .status("succeeded")
            .wakeId(UUID.randomUUID().toString())
            .callId("call")
            .fingerprint("fingerprint")
            .steps(List.of())
            .build();
    var original = conversation.last().finish(Conversation.COMPLETED, null);
    conversation = conversation.update(original.toBuilder().children(List.of(child)).build());
    for (int i = 0; i < Conversation.PAGE_SIZE; i++) {
      conversation =
          conversation.admit(input.toBuilder().operationId(UUID.randomUUID().toString()).build());
      conversation = conversation.update(conversation.last().finish(Conversation.COMPLETED, null));
    }
    try (var store = new SqliteConversations(profile)) {
      store.admit(conversation);
    }
    try (var store = new SqliteConversations(profile)) {
      Conversation restored = store.require(id);
      assertThat(store.list().getFirst().get("attention"))
          .isEqualTo(List.of(Map.of("kind", "task", "taskId", first)));
      var request =
          WorkspaceRequest.builder()
              .callId("write")
              .tool("write_file")
              .path("survey.txt")
              .digest("digest")
              .preview("不应出现在侧栏")
              .build();
      var proposal = Conversation.Effect.pending(UUID.randomUUID().toString(), request);
      var next =
          restored.admit(input.toBuilder().operationId(UUID.randomUUID().toString()).build());
      store.save(restored, next, null, null);
      var paused =
          next.last().toBuilder().status(Conversation.AWAITING).effects(List.of(proposal)).build();
      var waiting = next.update(paused);
      store.save(next, waiting, paused, null);
      assertThat(store.list().getFirst().get("attention"))
          .isEqualTo(List.of(Map.of("kind", "approval", "taskId", paused.taskId())));
      var decision = proposal.toBuilder().approved(false).build();
      var decided = paused.toBuilder().effects(List.of(decision)).build();
      store.save(waiting, waiting.update(decided), decided, null);
    }
    try (var store = new SqliteConversations(profile)) {
      var latest = store.require(id);
      assertThat(store.list().getFirst().get("attention"))
          .isEqualTo(List.of(Map.of("kind", "task", "taskId", latest.last().taskId())));
      assertThat(latest.view()).containsEntry("status", "running");
      verifyNoInteractions(model);
    }
  }

  @Test
  void finishingDuringAdmissionCannotOverwriteThePreviousAnswerWithARunningSnapshot()
      throws Exception {
    var inModel = new CountDownLatch(1);
    var finish = new CountDownLatch(1);
    when(model.stream(anyList(), any(), any()))
        .thenAnswer(
            invocation -> {
              inModel.countDown();
              assertThat(finish.await(8, TimeUnit.SECONDS)).isTrue();
              return answer("已交付的正文");
            })
        .thenAnswer(invocation -> answer("补充正文"));
    try (Client client = new Client(profile)) {
      client.ok("send", send("原始任务", "read"));
      assertThat(inModel.await(8, TimeUnit.SECONDS)).isTrue();
      var next = send("追加要求", "read");
      client.error("send", next, LocalFailure.BUSY);
      finish.countDown();
      client.event("done");
      client.ok("send", next);
      client.event("done");
      var messages = client.get().get("messages");
      assertThat(messages.size()).isEqualTo(4);
      assertThat(messages.at("/1/text").asString()).isEqualTo("已交付的正文");
      assertThat(messages.at("/3/text").asString()).isEqualTo("补充正文");
    }
  }

  private String businessStorage() throws java.io.IOException {
    return new String(
        Files.readAllBytes(profile.resolve("agent.db")), java.nio.charset.StandardCharsets.UTF_8);
  }

  @Test
  void listAndDeleteOnlyManageSqliteConversations() throws Exception {
    when(model.stream(anyList(), any(), any())).thenReturn(answer("这是当前对话。"));
    try (Client first = new Client(profile)) {
      first.ok("send", send("开始", "read"));
      first.event("done");
    }
    Path untouched = Files.writeString(profile.resolve(id + ".json"), "保留现有文件");
    try (Client client = new Client(profile)) {
      assertThat(client.ok("list", Map.of()).path("conversations")).hasSize(1);
      assertThat(client.get().at("/messages/1/text").asString()).contains("当前对话");
      client.ok("delete", ref());
      assertThat(client.ok("list", Map.of()).path("conversations")).isEmpty();
    }
    assertThat(untouched).hasContent("保留现有文件");
    assertThat(profile.resolve(id + ".durable")).doesNotExist();
    verify(model).stream(anyList(), any(), any());
  }

  @Test
  void powerLossAfterApprovalIsUnknownAndAnUnstartedTurnRequiresReauthorization() throws Exception {
    var request =
        WorkspaceRequest.builder()
            .callId("call-1")
            .tool("write_file")
            .path("test.md")
            .preview("完整预览")
            .digest("digest")
            .build();
    var approved =
        Conversation.Input.builder()
            .operationId(UUID.randomUUID().toString())
            .text("写入测试材料" + "长".repeat(25000) + "末尾私有样本")
            .model(GPT)
            .access("edit")
            .build();
    Conversation conversation = Conversation.empty(id, null).admit(approved);
    String other = UUID.randomUUID().toString();
    try (var files = new SqliteConversations(profile)) {
      files.admit(conversation);
      files.admit(Conversation.empty(other, null).admit(approved));
      var queue = new LinkedBlockingQueue<Map<String, Object>>();
      var run =
          new LocalRun(
              new LocalJournal(files, queue::add, conversation),
              conversation.last(),
              CommandMode.NONE);
      // 模拟派发进入执行态、尚未收到工具回执就丢失宿主。
      var effect =
          Conversation.Effect.pending(UUID.randomUUID().toString(), request).toBuilder()
              .approval(com.donts.backend.agent.domain.approval.ApprovalState.EXECUTING)
              .build();
      run.recordEffect(run.turn().toBuilder().effects(List.of(effect)).build(), null);
      run.cancel();
      assertThatThrownBy(() -> run.output().accept("迟到的答复"))
          .isInstanceOf(CancellationException.class);
    }
    try (Client client = new Client(profile)) {
      JsonNode original = client.get();
      assertThat(original.get("status").asString()).isEqualTo("unknown");
      assertThat(original.at("/messages/1/effects/0/state").asString()).isEqualTo("unknown");
      assertThat(client.ok("get", Map.of("conversationId", other)).get("resumable").asBoolean())
          .isTrue();
      verifyNoInteractions(model);
      // 新一轮由用户主动发起。上次超出原文窗口的目标也需要保留审批后结果未知的事实。
      List<List<Msg>> calls = new ArrayList<>();
      when(model.stream(anyList(), any(), any()))
          .thenAnswer(
              invocation -> {
                calls.add(invocation.getArgument(0));
                return answer("请核对后再操作");
              });
      Map<String, Object> followUp = new HashMap<>(send("上次写完了吗？", "read"));
      followUp.remove("workspace");
      followUp.remove("workspaceIdentity");
      client.ok("send", followUp);
      assertThat(client.event("done").path("status").asString()).isEqualTo("completed");
      assertThat(calls).hasSize(1);
      assertThat(JsonUtils.toJson(calls.getFirst()))
          .contains("写入测试材料", "write_file=unknown", "outcome_unknown", "上次写完了吗？")
          .doesNotContain("末尾私有样本", "完整预览", "迟到的答复", "read_ref");
    }
  }

  @Test
  void oneTurnMcpHasSeparateCredentialsAndCannotChangeDestinationOrRearmOnReplay()
      throws Exception {
    String endpoint = "https://mcp.example.org/reviews";
    String bearer = "bearer-" + UUID.randomUUID();
    String name = "lookup_ticket";
    Map<String, Object> config =
        new HashMap<>(Map.of("endpoint", endpoint, "readTools", List.of(name), "token", SECRET));
    Map<String, Object> send = new HashMap<>(send("查外部工单", "read"));
    send.put("mcp", config);
    List<List<Msg>> prompts = new ArrayList<>();
    List<List<String>> visible = new ArrayList<>();
    when(model.stream(anyList(), any(), any()))
        .thenAnswer(
            invocation -> {
              prompts.add(invocation.getArgument(0));
              List<ToolSchema> schemas = invocation.getArgument(1);
              visible.add(schemas.stream().map(ToolSchema::getName).toList());
              return switch (prompts.size()) {
                case 1, 2 ->
                    call(
                        "tool_search",
                        Map.of("connectionId", "local", "kind", "read", "query", name));
                case 3 -> answer("用户没有批准读取外部服务。");
                default -> answer("只使用项目文件。");
              };
            });
    String task;
    try (Client client = new Client(profile)) {
      send.put("apiKey", SECRET);
      client.error("send", send, "invalid_request");
      send.remove("apiKey");
      config.put("token", bearer);
      config.put("endpoint", endpoint + "/" + bearer);
      client.error("send", send, "invalid_request");
      config.put("endpoint", "http://127.0.0.1/mcp");
      client.error("send", send, "invalid_request");
      assertThat(client.ok("list", Map.of()).get("conversations")).isEmpty();
      assertThat(prompts).isEmpty();
      config.put("endpoint", endpoint);
      task = client.ok("send", send).get("taskId").asString();
      JsonNode preview = client.event("approval");
      assertThat(preview.path("tool").asString()).isEqualTo("mcp_discover");
      assertThat(preview.path("preview").asString()).contains(endpoint, name);
      String request = preview.get("approvalId").asString();
      client.ok("decide", decision(request, false));
      JsonNode done = client.event("done");
      assertThat(done.get("effects")).hasSize(1);
      assertThat(done.at("/effects/0/state").asString()).isEqualTo("denied");
      client.error("decide", decision(request, true), "approval_expired");
      assertThat(client.frames.toString()).doesNotContain(bearer);
    }
    assertThat(businessStorage()).doesNotContain(SECRET, bearer, endpoint, "只读取远程 MCP 目录");
    try (Client client = new Client(profile)) {
      assertThat(client.ok("send", send).get("taskId").asString()).isEqualTo(task);
      config.put("endpoint", "https://other.example.org/mcp");
      client.error("send", send, "operation_conflict");
      send.remove("mcp");
      client.error("send", send, "operation_conflict");
      client.ok("send", send("这轮只看项目", "read"));
      assertThat(client.event("done").get("effects")).isEmpty();
      assertThat(client.get().toString()).doesNotContain(SECRET, bearer, endpoint);
    }
    assertThat(prompts).hasSize(4);
    assertThat(JsonUtils.toJson(prompts)).doesNotContain(SECRET, bearer, endpoint);
    assertThat(visible.getLast()).doesNotContain("mcp_call", "write_file", "execute");
  }

  @Test
  void appWithoutBundledServiceDoesNotOfferOrAdmitCommands() throws Exception {
    var params = new HashMap<>(send("核对计划", "execute"));
    try (Client client = new Client(profile, true)) {
      JsonNode capabilities = client.ok("capabilities", Map.of("workspace", project.toString()));
      assertThat(capabilities.get("commandMode").asString()).isEqualTo("none");
      client.error("send", params, "invalid_request");
      params.put("commandMode", "shell");
      client.error("send", params, "command_unavailable");
      assertThat(client.ok("list", Map.of()).get("conversations")).isEmpty();
    }
    verifyNoInteractions(model);
  }

  @Test
  void sendingRequiresExplicitAccessAndMatchingShellAuthorization() throws Exception {
    var params = new HashMap<>(send("核对计划", "execute"));
    try (Client client = new Client(profile)) {
      params.remove("access");
      client.error("send", params, "invalid_request");
      params.put("access", "read");
      params.put("commandMode", "shell");
      client.error("send", params, "invalid_request");
      params.put("access", "execute");
      params.put("commandMode", "unsupported");
      client.error("send", params, "invalid_request");
      assertThat(client.ok("list", Map.of()).get("conversations")).isEmpty();
    }
    verifyNoInteractions(model);
  }

  @Test
  @org.junit.jupiter.api.condition.EnabledOnOs(org.junit.jupiter.api.condition.OS.MAC)
  void partialScriptTimeoutRetainsCauseAcrossRestartWithoutReplayingWrites() throws Exception {
    String command = "printf check >> partial.txt; sleep 15";
    when(model.stream(anyList(), any(), any()))
        .thenReturn(call("execute", Map.of("command", command, "timeout_seconds", 1)));
    Map<String, Object> params = new HashMap<>(send("运行检查", "execute"));
    params.put("commandMode", "shell");
    String task;
    try (Client client = new Client(profile)) {
      task = client.ok("send", params).get("taskId").asString();
      JsonNode approval = client.event("approval");
      assertThat(approval.path("preview").asString()).endsWith(command);
      assertThat(approval.get("commandMode").asString()).isEqualTo("shell");
      JsonNode active = client.get();
      assertThat(active.get("commandMode").asString()).isEqualTo("shell");
      assertThat(active.at("/approval/approvalId")).isEqualTo(approval.get("approvalId"));
      client.ok("decide", decision(approval.get("approvalId").asString(), true));
      JsonNode done = client.event("done");
      assertThat(done.path("status").asString()).isEqualTo("unknown");
      assertThat(done.at("/effects/0/command/code").asString()).isEqualTo("command_timeout");
    }
    try (Client reopened = new Client(profile)) {
      assertThat(reopened.ok("send", params).get("taskId").asString()).isEqualTo(task);
      JsonNode effect = reopened.get().at("/messages/1/effects/0");
      assertThat(effect.path("state").asString()).isEqualTo("unknown");
      assertThat(effect.at("/command/code").asString()).isEqualTo("command_timeout");
      assertThat(effect.at("/command/exitCode").isIntegralNumber()).isFalse();
      assertThat(Files.readString(project.resolve("partial.txt"))).isEqualTo("check");
    }
    assertThat(businessStorage()).doesNotContain(command, SECRET);
    verify(model).stream(anyList(), any(), any());
  }

  @Test
  void streamsLiveStepsThinkingAndPersistsTimingAcrossRestart() throws Exception {
    Files.writeString(project.resolve("guide.md"), "目录说明");
    io.agentscope.core.message.ThinkingBlock thought =
        io.agentscope.core.message.ThinkingBlock.builder().thinking("先读 guide.md 再概括结构").build();
    io.agentscope.core.message.ToolUseBlock read =
        io.agentscope.core.message.ToolUseBlock.builder()
            .id(UUID.randomUUID().toString())
            .name("read_file")
            .input(Map.of("path", "guide.md"))
            .content(JsonUtils.toJson(Map.of("path", "guide.md")))
            .build();
    io.agentscope.core.model.ChatUsage usage =
        io.agentscope.core.model.ChatUsage.builder()
            .inputTokens(12)
            .outputTokens(6)
            .cachedTokens(0)
            .build();
    when(model.stream(anyList(), any(), any()))
        .thenReturn(
            reactor.core.publisher.Flux.just(
                io.agentscope.core.model.ChatResponse.builder()
                    .content(List.of(thought, read))
                    .usage(usage)
                    .finishReason("tool_calls")
                    .build()),
            answer("已阅读 guide.md。"));
    try (Client client = new Client(profile)) {
      client.ok("send", send("概括 guide.md", "read"));
      JsonNode done = client.event("done");
      assertThat(done.path("status").asString()).isEqualTo("completed");
      assertThat(done.path("startedAt").asLong()).isPositive();
      assertThat(done.path("finishedAt").asLong())
          .isGreaterThanOrEqualTo(done.path("startedAt").asLong());
      assertThat(done.path("activeMillis").asLong()).isGreaterThanOrEqualTo(0L);
      assertThat(done.at("/steps/0/tool").asString()).isEqualTo("read_file");
      assertThat(done.at("/steps/0/path").asString()).isEqualTo("guide.md");
      assertThat(done.at("/steps/0/durationMs").asLong()).isGreaterThanOrEqualTo(0L);
      assertThat(client.frames)
          .anySatisfy(
              frame -> {
                assertThat(frame.path("event").asString()).isEqualTo("thinking");
                assertThat(frame.path("text").asString()).contains("先读 guide.md");
              });
      assertThat(client.frames)
          .anySatisfy(
              frame -> {
                assertThat(frame.path("event").asString()).isEqualTo("step");
                assertThat(frame.path("index").asInt()).isEqualTo(0);
                assertThat(frame.path("tool").asString()).isEqualTo("read_file");
                assertThat(frame.path("status").asString()).isEqualTo("completed");
                assertThat(frame.path("durationMs").asLong()).isGreaterThanOrEqualTo(0L);
              });
    }
    assertThat(businessStorage()).doesNotContain("先读 guide.md", "目录说明");
    try (Client reopened = new Client(profile)) {
      JsonNode answer = reopened.get().at("/messages/1");
      assertThat(answer.path("startedAt").asLong()).isPositive();
      assertThat(answer.path("finishedAt").asLong()).isPositive();
      assertThat(answer.path("activeMillis").asLong()).isGreaterThanOrEqualTo(0L);
      assertThat(answer.at("/steps/0/durationMs").asLong()).isGreaterThanOrEqualTo(0L);
    }
  }
}
