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
import java.nio.file.attribute.PosixFilePermissions;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.CancellationException;
import java.util.concurrent.FutureTask;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import reactor.core.publisher.Flux;
import tools.jackson.databind.JsonNode;

/** 只在供应商处模拟模型响应。客户端、运行循环、文件工具、审批和重启均走真实边界。 */
class DesktopConversationTest {
  @TempDir Path temp;
  private Path project;
  private Path profile;
  private final String id = UUID.randomUUID().toString();
  private final Model model = mock(Model.class);
  private final AgentModelFactory factory = mock(AgentModelFactory.class);
  private static final String SECRET = "model-secret-synthetic-example";

  @BeforeEach
  void setUp() throws Exception {
    project = Files.createDirectory(temp.resolve("project"));
    profile = temp.resolve("profile");
    when(model.getModelName()).thenReturn("gpt-4.1-mini");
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
      task = client.ok("send", params).get("taskId").asString();
      JsonNode done = client.event("done");
      assertThat(done.get("taskId").asString()).isEqualTo(task);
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
            names -> assertThat(names).containsExactlyInAnyOrder("list_files", "read_file"));
  }

  @Test
  void fileChangeWaitsForItsOwnApprovalAndDoesNotReplayAfterRestart() throws Exception {
    Path target = project.resolve("todo.txt");
    when(model.stream(anyList(), any(), any()))
        .thenReturn(
            call("write_file", Map.of("path", "todo.txt", "content", "领取材料")), answer("已创建"),
            call("edit_file", Map.of("path", "todo.txt", "old_string", "领取", "new_string", "签收")),
                answer("已拒绝"));
    Map<String, Object> create = send("写入提醒", "edit");
    try (Client client = new Client(profile)) {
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
    verify(model, times(4)).stream(anyList(), any(), any());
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
  void powerLossAfterApprovalIsUnknownAndAnUnapprovedTurnOnlyInterrupted() throws Exception {
    var request = new WorkspaceRequest("call-1", "write_file", "test.md", "完整预览", "digest");
    var approved =
        new Conversation.Input(
            UUID.randomUUID().toString(), "写入", "openai", "gpt-4.1-mini", "edit");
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
    }
    verifyNoInteractions(model);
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
        "provider",
        "openai",
        "model",
        "gpt-4.1-mini",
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
                DesktopMain.serve(data, input, protocol, new DesktopEngine(access -> factory));
                return null;
              });
      Thread.startVirtualThread(process);
      assertThat(ok("hello", Map.of()).get("version").asInt()).isEqualTo(1);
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
