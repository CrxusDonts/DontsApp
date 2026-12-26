package com.donts.backend.desktop;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.Mockito.*;

import com.donts.backend.agent.infrastructure.engine.model.AgentModelFactory;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.desktop.workspace.WorkspaceRequest;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.ChatUsage;
import io.agentscope.core.model.Model;
import io.agentscope.core.model.ToolSchema;
import java.io.ByteArrayOutputStream;
import java.io.PipedInputStream;
import java.io.PipedOutputStream;
import java.io.PrintStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.BasicFileAttributes;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.CancellationException;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.FutureTask;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import reactor.core.publisher.Flux;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.node.ObjectNode;

/** 只在供应商处模拟模型响应。客户端、运行循环、文件工具、审批和重启均走真实边界。 */
class DesktopConversationTest {
  @TempDir Path temp;
  private Path project;
  private String identity;
  private Path profile;
  private final String id = UUID.randomUUID().toString();
  private final Model model = mock(Model.class);
  private final AgentModelFactory factory = mock(AgentModelFactory.class);
  private static final String MODEL_NAME = "gpt-6.2-sol";
  private static final String SECRET = "model-secret-synthetic-example";

  @BeforeEach
  void setUp() throws Exception {
    project = Files.createDirectory(temp.resolve("project"));
    identity = Files.readAttributes(project, BasicFileAttributes.class).fileKey().toString();
    profile = temp.resolve("profile");
    when(model.getModelName()).thenReturn(MODEL_NAME);
    when(factory.createBound(any(), any())).thenReturn(model);
  }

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
    Path stored = profile.resolve(id + ".json");
    assertThat(Files.getPosixFilePermissions(stored))
        .isEqualTo(PosixFilePermissions.fromString("rw-------"));
    assertThat(Files.readString(stored)).doesNotContain(SECRET, "apiKey", "唯一代号是");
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
  void cancelAndEofRevokePendingWritesWhileANewAccountHasNoAccessToTheOldHistory()
      throws Exception {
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
    }
    try (Client reopened = new Client(profile)) {
      assertThat(reopened.get().get("status").asString()).isIn("idle", "interrupted");
      assertThat(reopened.get().toString()).doesNotContain("awaiting_approval");
      assertThat(project.resolve("cancelled.txt")).doesNotExist();
    }
  }

  @Test
  void finishingDuringAdmissionCannotOverwriteThePreviousAnswerWithARunningSnapshot()
      throws Exception {
    var reading = new CountDownLatch(1);
    var done = new CountDownLatch(1);
    DesktopEngine engine = mock(DesktopEngine.class);
    when(engine.execute(any(), any(), any(), any(), any(), any()))
        .thenAnswer(
            invocation -> {
              assertThat(reading.await(5, TimeUnit.SECONDS)).isTrue();
              return "已交付的正文";
            })
        .thenReturn("补充正文");
    try (var files = spy(new ConversationFiles(profile));
        var host =
            new DesktopHost(
                files,
                engine,
                frame -> {
                  if ("done".equals(frame.get("event"))) {
                    done.countDown();
                  }
                },
                new DesktopMemory(files),
                false)) {
      host.handle("1", "send", send("原始任务", "read"));
      doAnswer(
              invocation -> {
                Object running = invocation.callRealMethod();
                reading.countDown();
                assertThat(done.await(5, TimeUnit.SECONDS)).isTrue();
                return running;
              })
          .doCallRealMethod()
          .when(files)
          .load(id);
      var next = send("追加要求", "read");
      assertThatThrownBy(() -> host.handle("2", "send", next))
          .isInstanceOf(DesktopFailure.class)
          .hasMessage(DesktopFailure.BUSY);
      host.handle("3", "send", next);
      var turns = files.require(id).turns();
      assertThat(turns).hasSize(2);
      assertThat(turns.getFirst().status()).isEqualTo("completed");
      assertThat(turns.getFirst().answer()).isEqualTo("已交付的正文");
    }
  }

  @Test
  void unsupportedHistoryDoesNotBlockOtherConversationsOrAllowOverwrite() throws Exception {
    when(model.stream(anyList(), any(), any())).thenReturn(answer("这是当前对话。"));
    try (Client first = new Client(profile)) {
      first.ok("send", send("开始", "read"));
      first.event("done");
    }
    String future = UUID.randomUUID().toString();
    String damaged = UUID.randomUUID().toString();
    String invalidEffect = UUID.randomUUID().toString();
    Path good = profile.resolve(id + ".json");
    Path unsupported = profile.resolve(future + ".json");
    String content =
        Files.readString(good).replace(id, future).replace("\"version\":1", "\"version\":2");
    Files.writeString(unsupported, content);
    Files.writeString(profile.resolve(damaged + ".json"), "{");
    ObjectNode broken = JsonUtils.fromJson(Files.readString(good), ObjectNode.class);
    broken.put("id", invalidEffect);
    ObjectNode active = (ObjectNode) broken.at("/turns/0");
    active.put("status", "running");
    active.putArray("effects").addObject().put("tool", "execute").putNull("state");
    Path brokenPath =
        Files.writeString(profile.resolve(invalidEffect + ".json"), broken.toString());
    try (Client client = new Client(profile)) {
      JsonNode history = client.ok("list", Map.of()).path("conversations");
      assertThat(history).hasSize(4);
      assertThat(history)
          .filteredOn(item -> item.path("unavailable").asBoolean(false))
          .extracting(item -> item.get("id").asString())
          .containsExactlyInAnyOrder(future, damaged, invalidEffect);
      for (String problem : List.of(future, damaged, invalidEffect)) {
        Map<String, Object> request = new HashMap<>(send("新消息", "read"));
        request.put("conversationId", problem);
        client.error("send", request, "storage_error");
        client.error("delete", Map.of("conversationId", problem), "storage_error");
      }
      assertThat(client.get().at("/messages/1/text").asString()).contains("当前对话");
      client.ok("delete", ref());
      assertThat(client.ok("list", Map.of()).path("conversations")).hasSize(3);
    }
    assertThat(brokenPath).hasContent(broken.toString());
    assertThat(unsupported).hasContent(content);
    assertThat(profile.resolve(damaged + ".json")).hasContent("{");
    verify(model).stream(anyList(), any(), any());
  }

  @Test
  void powerLossAfterApprovalIsUnknownAndAnUnapprovedTurnOnlyInterrupted() throws Exception {
    var request = new WorkspaceRequest("call-1", "write_file", "test.md", "完整预览", "digest");
    var approved =
        new Conversation.Input(
            UUID.randomUUID().toString(),
            "写入测试材料" + "长".repeat(25000) + "末尾私有样本",
            "openai",
            MODEL_NAME,
            "edit");
    Conversation conversation = new Conversation(1, id, null, 0, List.of()).admit(approved);
    String other = UUID.randomUUID().toString();
    try (var files = new ConversationFiles(profile)) {
      files.save(conversation);
      files.save(new Conversation(1, other, null, 0, List.of()).admit(approved));
      var queue = new LinkedBlockingQueue<Map<String, Object>>();
      var run = new LocalRun(conversation, files, queue::add);
      var confirm = new FutureTask<>(() -> run.confirm(request));
      Thread.startVirtualThread(confirm);
      run.decide((String) queue.poll(5, TimeUnit.SECONDS).get("approvalId"), true);
      assertThat(confirm.get(5, TimeUnit.SECONDS)).isTrue();
      // 模拟授权已记录，但工具还没回报执行结果时进程消失。
      run.cancel();
      assertThatThrownBy(() -> run.accept("迟到的答复")).isInstanceOf(CancellationException.class);
    }
    try (Client client = new Client(profile)) {
      JsonNode original = client.get();
      assertThat(original.get("status").asString()).isEqualTo("unknown");
      assertThat(original.at("/messages/1/effects/0/state").asString()).isEqualTo("unknown");
      assertThat(client.ok("get", Map.of("conversationId", other)).get("status").asString())
          .isEqualTo("interrupted");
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
      client.error("send", send, "invalid_request");
      config.put("token", bearer);
      config.put("endpoint", endpoint + "/" + SECRET);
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
    assertThat(Files.readString(profile.resolve(id + ".json")))
        .doesNotContain(SECRET, bearer, endpoint, "只读取远程 MCP 目录");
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
      assertThat(capabilities.get("execute").asBoolean()).isFalse();
      client.error("send", params, "invalid_request");
      for (String mode : List.of("shell", "pipeline")) {
        params.put("commandMode", mode);
        client.error("send", params, "command_unavailable");
      }
      assertThat(client.ok("list", Map.of()).get("conversations")).isEmpty();
    }
    verifyNoInteractions(model);
  }

  @Test
  void oldPipelineReceiptsCanBeReadAndReplayedButCannotAuthorizeAnotherCommand() throws Exception {
    var params = new HashMap<>(send("核对计划", "execute"));
    params.put("commandMode", "pipeline");
    String task = UUID.randomUUID().toString();
    String receipt =
        """
        {"version":1,"id":"%s","root":%s,"updatedAt":1,"turns":[
          {"input":{"operationId":"%s","text":"核对计划","provider":"openai",
                    "model":"%s","access":"execute","commandMode":"pipeline"},
           "taskId":"%s","status":"completed","answer":"没找到。","requests":2,"settled":0,
           "effects":[{"id":"old","tool":"execute","path":".","digest":"hash",
                       "state":"resolved","status":"failed",
                       "command":{"failedStage":2,"exitCode":1,"code":"command_failed"}}]}]}
        """
            .formatted(
                id,
                JsonUtils.toJson(new Conversation.Grant(project.toString(), identity)),
                params.get("operationId"),
                MODEL_NAME,
                task);
    Files.createDirectory(
        profile,
        PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rwx------")));
    Path path = Files.writeString(profile.resolve(id + ".json"), receipt);
    try (Client client = new Client(profile)) {
      JsonNode message = client.get().at("/messages/1");
      assertThat(message.get("commandMode").asString()).isEqualTo("pipeline");
      JsonNode command = message.at("/effects/0/command");
      assertThat(command.get("failedStage").asInt()).isEqualTo(2);
      assertThat(command.get("exitCode").asInt()).isEqualTo(1);
      assertThat(command.get("code").asString()).isEqualTo("command_failed");
      assertThat(client.ok("send", params).get("taskId").asString()).isEqualTo(task);
      params.put("commandMode", "shell");
      client.error("send", params, "operation_conflict");
      params.put("operationId", UUID.randomUUID().toString());
      params.put("commandMode", "pipeline");
      client.error("send", params, "command_unavailable");
    }
    assertThat(path).hasContent(receipt);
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
    assertThat(Files.readString(profile.resolve(id + ".json"))).doesNotContain(command, SECRET);
    verify(model).stream(anyList(), any(), any());
  }

  private Map<String, Object> ref() {
    return Map.of("conversationId", id);
  }

  private Map<String, Object> decision(String approval, boolean allow) {
    return Map.of("conversationId", id, "approvalId", approval, "approved", allow);
  }

  private Map<String, Object> send(String text, String access) {
    return Map.of(
        "conversationId",
        id,
        "operationId",
        UUID.randomUUID().toString(),
        "text",
        text,
        "workspace",
        project.toString(),
        "workspaceIdentity",
        identity,
        "provider",
        "openai",
        "model",
        MODEL_NAME,
        "apiKey",
        SECRET,
        "access",
        access);
  }

  private Flux<ChatResponse> call(String name, Map<String, Object> input) {
    ToolUseBlock block =
        ToolUseBlock.builder()
            .id(UUID.randomUUID().toString())
            .name(name)
            .input(input)
            .content(JsonUtils.toJson(input))
            .build();
    return response(block, "tool_calls");
  }

  private Flux<ChatResponse> answer(String value) {
    return response(TextBlock.builder().text(value).build(), "stop");
  }

  private Flux<ChatResponse> response(
      io.agentscope.core.message.ContentBlock content, String finish) {
    ChatUsage usage = ChatUsage.builder().inputTokens(10).outputTokens(5).cachedTokens(0).build();
    ChatResponse value =
        ChatResponse.builder().content(List.of(content)).usage(usage).finishReason(finish).build();
    return Flux.just(value);
  }

  private final class Client implements AutoCloseable {
    final List<JsonNode> frames = new ArrayList<>();
    final BlockingQueue<String> responses = new LinkedBlockingQueue<>();
    final PipedOutputStream output = new PipedOutputStream();
    final FutureTask<Void> process;
    int cursor;
    int sequence;

    Client(Path data) throws Exception {
      this(data, false);
    }

    Client(Path data, boolean app) throws Exception {
      PipedInputStream input = new PipedInputStream(output);
      var protocol =
          new PrintStream(
              new ByteArrayOutputStream() {
                @Override
                public synchronized void flush() {
                  if (size() != 0) {
                    responses.add(toString(StandardCharsets.UTF_8));
                    reset();
                  }
                }
              });
      process =
          new FutureTask<>(
              () -> {
                DesktopMain.serve(data, input, protocol, new DesktopEngine(access -> factory), app);
                return null;
              });
      Thread.startVirtualThread(process);
      assertThat(ok("hello", Map.of()).get("version").asInt()).isEqualTo(2);
    }

    JsonNode get() throws Exception {
      return ok("get", ref());
    }

    JsonNode ok(String method, Map<String, Object> params) throws Exception {
      JsonNode result = request(method, params);
      assertThat(result.has("error")).as(result.toString()).isFalse();
      return result.get("result");
    }

    void error(String method, Map<String, Object> params, String expected) throws Exception {
      assertThat(request(method, params).at("/error/code").asString()).isEqualTo(expected);
    }

    JsonNode request(String method, Map<String, Object> params) throws Exception {
      String token = Integer.toString(++sequence);
      byte[] body =
          (JsonUtils.toJson(Map.of("id", token, "method", method, "params", params)) + "\n")
              .getBytes(StandardCharsets.UTF_8);
      output.write(body);
      output.flush();
      JsonNode frame;
      do {
        frame = next();
      } while (!frame.has("id"));
      assertThat(frame.get("id").asString()).isEqualTo(token);
      return frame;
    }

    JsonNode event(String event) throws Exception {
      while (true) {
        if (cursor == frames.size()) {
          next();
        }
        JsonNode frame = frames.get(cursor++);
        if (frame.has("event")) {
          if (event.equals(frame.get("event").asString())) {
            return frame;
          }
          assertThat(frame.get("event").asString()).as(frame.toString()).isNotEqualTo("done");
        }
      }
    }

    JsonNode next() throws Exception {
      String raw = responses.poll(12, TimeUnit.SECONDS);
      assertThat(raw).isNotNull().doesNotContain(SECRET);
      JsonNode frame = JsonUtils.sharedMapper().readTree(raw);
      frames.add(frame);
      return frame;
    }

    public void close() throws Exception {
      output.close();
      process.get(6, TimeUnit.SECONDS);
    }
  }
}
