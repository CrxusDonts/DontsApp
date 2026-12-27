package com.donts.backend.agent.local;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.local.mcp.McpLoopbackFixture;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

class LocalMcpApprovalTest extends LocalScenario {
  @Test
  void reattachingRebuildsTheSamePendingDiscoveryWithoutReissuingTheModelCall() throws Exception {
    String name = "lookup_ticket";
    String endpoint = McpLoopbackFixture.SERVICE;
    String token = "bearer-" + UUID.randomUUID();
    var params = new HashMap<>(send("查外部工单", "read"));
    params.put("mcp", Map.of("endpoint", endpoint, "readTools", List.of(name), "token", token));
    var attempts = new AtomicInteger();
    when(model.stream(anyList(), any(), any()))
        .thenAnswer(
            ignored ->
                attempts.incrementAndGet() == 1
                    ? call(
                        "tool_search",
                        Map.of("connectionId", "local", "kind", "read", "query", name))
                    : answer("已按要求停止查询。"));

    String approval;
    String task;
    try (Client first = new Client(profile)) {
      task = first.ok("send", params).path("taskId").asString();
      approval = first.event("approval").path("approvalId").asString();
    }
    try (var files = Files.walk(profile)) {
      for (var file : files.filter(Files::isRegularFile).toList()) {
        assertThat(new String(Files.readAllBytes(file), StandardCharsets.ISO_8859_1))
            .doesNotContain(SECRET, token, endpoint);
      }
    }
    try (Client next = new Client(profile)) {
      assertThat(next.get().path("requiresMcp").asBoolean()).isTrue();
      var missing = new HashMap<>(params);
      missing.remove("mcp");
      next.error("resume", missing, "mcp_changed");
      assertThat(next.ok("resume", params).at("/taskIds/0").asString()).isEqualTo(task);
      var restored = next.event("approval");
      assertThat(restored.path("approvalId").asString()).isEqualTo(approval);
      assertThat(restored.path("tool").asString()).isEqualTo("mcp_discover");
      assertThat(restored.path("preview").asString())
          .contains(endpoint, name)
          .doesNotContain(token);
      assertThat(attempts.get()).isOne();
      next.ok("decide", decision(approval, false));
      var done = next.event("done");
      assertThat(done.path("steps")).hasSize(1);
      assertThat(done.at("/steps/0/tool").asString()).isEqualTo("tool_search");
      assertThat(done.at("/steps/0/status").asString()).isEqualTo("failed");
      assertThat(done.path("effects")).hasSize(1);
      assertThat(done.at("/effects/0/state").asString()).isEqualTo("denied");
      assertThat(done.path("status").asString()).isEqualTo("completed");
      assertThat(attempts.get()).isEqualTo(2);
    }
  }
}
