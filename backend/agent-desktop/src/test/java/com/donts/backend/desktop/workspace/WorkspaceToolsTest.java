package com.donts.backend.desktop.workspace;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolResultState;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.ToolCallParam;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.BasicFileAttributes;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CancellationException;
import java.util.concurrent.atomic.AtomicBoolean;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import reactor.core.publisher.Mono;
import tools.jackson.databind.JsonNode;

class WorkspaceToolsTest {
  @TempDir Path temp;

  @Test
  void readsTheProjectInPagesUntilTheConversationLosesItsGrant() throws IOException {
    Path docs = Files.createDirectory(temp.resolve("docs"));
    String readme = "构建应用🚀".repeat(1900) + "\n运行项目测试";
    Files.writeString(docs.resolve("README.md"), readme);
    AtomicBoolean active = new AtomicBoolean(true);
    List<AgentTool> tools = new WorkspaceTools(temp, active::get, null).tools();
    assertThat(tools).extracting(AgentTool::getName).containsExactly("list_files", "read_file");
    assertThat(tools).allMatch(AgentTool::isReadOnly);

    JsonNode root = result(tools, "list_files", Map.of());
    assertThat(root.get("entries").get(0).asString()).isEqualTo("docs/");
    JsonNode names = result(tools, "list_files", Map.of("path", "docs"));
    assertThat(names.get("entries").get(0).asString()).isEqualTo("README.md");
    Map<String, Object> path = Map.of("path", "docs/README.md");
    JsonNode first = result(tools, "read_file", path);
    assertThat(first.get("truncated").asBoolean()).isTrue();
    JsonNode last =
        result(
            tools,
            "read_file",
            Map.of("path", "docs/README.md", "offset", first.get("nextOffset").asInt()));
    assertThat(last.get("truncated").asBoolean()).isFalse();
    assertThat(first.get("sha256")).isEqualTo(last.get("sha256"));
    assertThat(first.get("content").asString() + last.get("content").asString()).isEqualTo(readme);

    active.set(false);
    assertThatThrownBy(() -> result(tools, "read_file", path))
        .isInstanceOf(CancellationException.class);
  }

  @Test
  void refusesAlternateRoutesToPrivateFilesAndAReplacedWorkspace() throws IOException {
    Path project = Files.createDirectory(temp.resolve("project"));
    Path outside = Files.writeString(temp.resolve("private.txt"), "outside");
    Files.writeString(project.resolve(".env"), "private");
    Files.writeString(project.resolve("id_rsa"), "private");
    Files.writeString(project.resolve("local.pem"), "private");
    Files.createSymbolicLink(project.resolve("copy"), outside);
    Files.createSymbolicLink(project.resolve("dir"), temp);
    Files.createLink(project.resolve("alias"), outside);
    String grant = Files.readAttributes(project, BasicFileAttributes.class).fileKey().toString();
    WorkspaceTools workspace = new WorkspaceTools(project, () -> true, null);
    assertThat(workspace.matchesRoot(grant)).isTrue();
    List<AgentTool> tools = workspace.tools();
    assertThat(result(tools, "list_files", Map.of()).get("entries").size()).isZero();
    for (String path :
        List.of(
            "../private.txt",
            outside.toString(),
            ".env",
            "id_rsa",
            "local.pem",
            "copy",
            "dir/private.txt",
            "alias")) {
      assertThat(result(tools, "read_file", Map.of("path", path)).get("status").asString())
          .isEqualTo("denied");
    }
    assertThat(result(tools, "list_files", Map.of("path", "dir")).get("status").asString())
        .isEqualTo("denied");

    Files.write(project.resolve("binary"), new byte[] {(byte) 0xc0, (byte) 0xff});
    Files.write(project.resolve("large"), new byte[1024 * 1024 + 1]);
    for (String path : List.of("binary", "large")) {
      assertThat(result(tools, "read_file", Map.of("path", path)).get("code").asString())
          .isEqualTo("invalid_text");
    }

    Files.move(project, temp.resolve("original"));
    Files.createDirectory(project);
    Files.writeString(project.resolve("README.md"), "unapproved");
    assertThat(new WorkspaceTools(project, () -> true, null).matchesRoot(grant)).isFalse();
    assertThat(result(tools, "read_file", Map.of("path", "README.md")).get("code").asString())
        .isEqualTo("workspace_changed");
  }

  static Mono<ToolResultBlock> call(
      List<AgentTool> tools, String name, String id, Map<String, Object> input) {
    AgentTool tool = tools.stream().filter(t -> t.getName().equals(name)).findFirst().orElseThrow();
    ToolUseBlock request = new ToolUseBlock(id, name, input);
    ToolCallParam args = ToolCallParam.builder().toolUseBlock(request).input(input).build();
    return tool.callAsync(args);
  }

  static JsonNode result(List<AgentTool> tools, String name, Map<String, Object> input) {
    return result(tools, name, UUID.randomUUID().toString(), input);
  }

  static JsonNode result(List<AgentTool> tools, String name, String id, Map<String, Object> input) {
    ToolResultBlock reply = call(tools, name, id, input).block(Duration.ofSeconds(10));
    assertThat(reply.getName()).isEqualTo(name);
    assertThat(reply.getId()).isEqualTo(id);
    String output = ((TextBlock) reply.getOutput().getFirst()).getText();
    JsonNode receipt = JsonUtils.sharedMapper().readTree(output.replaceFirst("^Error: ", ""));
    ToolResultState expected =
        receipt.get("status").asString().equals("ok")
            ? ToolResultState.SUCCESS
            : ToolResultState.ERROR;
    assertThat(reply.getState()).isEqualTo(expected);
    return receipt;
  }
}
