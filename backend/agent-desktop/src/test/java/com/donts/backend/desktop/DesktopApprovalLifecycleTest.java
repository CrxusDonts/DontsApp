package com.donts.backend.desktop;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.nio.file.Files;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import tools.jackson.databind.JsonNode;

/** 使用真实 IPC、Durable 和项目文件，只替换模型服务。 */
class DesktopApprovalLifecycleTest extends DesktopScenario {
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
