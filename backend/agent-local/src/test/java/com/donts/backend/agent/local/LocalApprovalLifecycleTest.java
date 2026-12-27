package com.donts.backend.agent.local;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import io.agentscope.core.message.Msg;
import io.agentscope.core.message.ToolUseBlock;
import java.nio.file.Files;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import tools.jackson.databind.JsonNode;

/** 使用真实 IPC、Durable 和项目文件，只替换模型服务。 */
class LocalApprovalLifecycleTest extends LocalScenario {
  @org.junit.jupiter.params.ParameterizedTest
  @org.junit.jupiter.params.provider.ValueSource(booleans = {true, false})
  void restoredApprovalRequiresTheOriginalVersionAndAReceiptForPrivateContext(boolean hasReceipt)
      throws Exception {
    var field = ToolUseBlock.METADATA_THOUGHT_SIGNATURE;
    var args = Map.<String, Object>of("path", "memo.txt", "content", "初稿");
    var call =
        ToolUseBlock.builder()
            .id("synthetic-signature")
            .name("write_file")
            .input(args)
            .content(com.donts.backend.common.json.JsonUtils.toJson(args))
            .metadata(Map.of(field, new byte[] {42}))
            .build();
    var observed = new java.util.ArrayList<Boolean>();
    when(model.stream(anyList(), any(), any()))
        .thenReturn(response(call, "tool_calls"))
        .thenAnswer(
            invocation -> {
              List<Msg> messages = invocation.getArgument(0);
              var resumed =
                  messages.stream()
                      .flatMap(m -> m.getContentBlocks(ToolUseBlock.class).stream())
                      .filter(tool -> tool.getId().equals(call.getId()))
                      .findFirst()
                      .orElseThrow();
              observed.add(
                  resumed.getMetadata() != null && resumed.getMetadata().containsKey(field));
              return answer("已拒绝");
            });
    var auth = new HashMap<>(send("准备初稿", "edit"));
    auth.put("model", GEMINI);
    try (Client initial = new Client(profile)) {
      initial.ok("send", auth);
      initial.event("approval");
    }
    if (!hasReceipt) {
      try (var files = new SqliteConversations(profile)) {
        int removed =
            files
                .database()
                .write(
                    db ->
                        LocalDatabase.update(
                            db,
                            "DELETE FROM model_context WHERE conversation_id=? AND operation_id=?",
                            id,
                            auth.get("operationId")));
        assertThat(removed).isPositive();
      }
    }
    try (Client resumed = new Client(profile)) {
      auth.keySet().removeAll(List.of("text", "operationId", "access"));
      var other =
          new LocalModel(
              GEMINI.profileId(),
              UUID.randomUUID().toString(),
              GEMINI.modelName(),
              GEMINI.apiStyle(),
              GEMINI.options(),
              GEMINI.effectiveSupportedEfforts());
      auth.put("model", other);
      resumed.error("resume", auth, "model_changed");
      assertThat(resumed.get().at("/resumeModel/version").asString()).isEqualTo(GEMINI.version());
      auth.put("model", GEMINI);
      resumed.ok("resume", auth);
      var proposal = resumed.event("approval");
      resumed.ok("decide", decision(proposal.get("approvalId").asString(), false));
      assertThat(resumed.event("done").get("status").asString()).isEqualTo("completed");
      assertThat(observed).containsExactly(hasReceipt);
      assertThat(project).isEmptyDirectory();
    }
  }

  @Test
  void fourWaitingConversationsFreeExecutionForAnIndependentTurn() throws Exception {
    when(model.stream(anyList(), any(), any()))
        .thenReturn(
            call("write_file", Map.of("path", "a.txt", "content", "A")),
            call("write_file", Map.of("path", "b.txt", "content", "B")),
            call("write_file", Map.of("path", "c.txt", "content", "C")),
            call("write_file", Map.of("path", "d.txt", "content", "D")),
            answer("第五段对话可正常运行"));
    try (Client client = new Client(profile)) {
      for (int i = 0; i < 4; i++) {
        var request = new HashMap<>(send("准备写入", "edit"));
        request.put("conversationId", UUID.randomUUID().toString());
        client.ok("send", request);
        assertThat(client.event("approval").get("conversationId").asString())
            .isEqualTo(request.get("conversationId"));
      }
      client.ok("send", send("现在有空吗", "read"));
      var done = client.event("done");
      assertThat(done.get("conversationId").asString()).isEqualTo(id);
      assertThat(done.get("text").asString()).contains("正常运行");
      assertThat(project).isEmptyDirectory();
    }
    verify(model, times(5)).stream(anyList(), any(), any());
  }

  @Test
  void restoredEditBindsTheVersionReadBeforeRestartAndCannotOverwriteLaterChanges()
      throws Exception {
    var path = Files.writeString(project.resolve("plan.md"), "校对周报");
    when(model.stream(anyList(), any(), any()))
        .thenReturn(
            call("read_file", Map.of("path", "plan.md")),
            call("edit_file", Map.of("path", "plan.md", "old_string", "校对", "new_string", "完成")),
            answer("已完成"),
            call("read_file", Map.of("path", "plan.md")),
            call("edit_file", Map.of("path", "plan.md", "old_string", "完成", "new_string", "提交")),
            answer("文件发生了变化"));
    JsonNode first;
    try (Client initial = new Client(profile)) {
      initial.ok("send", send("把校对改为完成", "edit"));
      first = initial.event("approval");
    }
    try (Client resumed = new Client(profile)) {
      var credentials = new HashMap<>(send("重新授权", "edit"));
      credentials.keySet().removeAll(java.util.List.of("text", "operationId", "access"));
      resumed.ok("resume", credentials);
      var restored = resumed.event("approval");
      assertThat(restored).isEqualTo(first);
      assertThat(path).hasContent("校对周报");
      var grant = decision(first.get("approvalId").asString(), true);
      resumed.ok("decide", grant);
      resumed.error("decide", grant, "approval_expired");
      assertThat(resumed.event("done").path("requests").asInt()).isEqualTo(3);
      assertThat(path).hasContent("完成周报");
      resumed.ok("send", send("把完成改为提交", "edit"));
      var next = resumed.event("approval");
      Files.writeString(path, "完成周报，请等我复核");
      resumed.ok("decide", decision(next.get("approvalId").asString(), true));
      assertThat(resumed.event("done").at("/effects/0/status").asString()).isEqualTo("failed");
      assertThat(path).hasContent("完成周报，请等我复核");
    }
    verify(model, times(6)).stream(anyList(), any(), any());
  }
}
