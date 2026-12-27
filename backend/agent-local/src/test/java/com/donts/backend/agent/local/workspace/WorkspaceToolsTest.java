package com.donts.backend.agent.local.workspace;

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
import java.nio.charset.StandardCharsets;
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
    List<AgentTool> tools =
        new WorkspaceTools(temp, active::get, null, WorkspaceTools.CommandMode.NONE).tools();
    assertThat(tools)
        .extracting(AgentTool::getName)
        .containsExactly("list_files", "read_file", "search_files");
    assertThat(tools).allMatch(AgentTool::isReadOnly);

    JsonNode root = result(tools, "list_files", Map.of("path", "./"));
    String folder = root.get("entries").get(0).asString();
    assertThat(folder).isEqualTo("docs/");
    JsonNode names = result(tools, "list_files", Map.of("path", folder));
    assertThat(names.get("path").asString()).isEqualTo("docs");
    assertThat(names.get("entries").get(0).asString()).isEqualTo("README.md");
    JsonNode search = result(tools, "search_files", Map.of("path", "./" + folder, "query", "测试"));
    String hit = search.get("matches").get(0).get("path").asString();
    assertThat(hit).isEqualTo("docs/README.md");
    Map<String, Object> path = Map.of("path", "./" + hit);
    JsonNode first = result(tools, "read_file", path);
    assertThat(first.get("path").asString()).isEqualTo(hit);
    assertThat(first.get("truncated").asBoolean()).isTrue();
    JsonNode last =
        result(
            tools,
            "read_file",
            Map.of("path", "docs/README.md", "offset", first.get("nextOffset").asInt()));
    assertThat(last.get("truncated").asBoolean()).isFalse();
    assertThat(first.get("sha256")).isEqualTo(last.get("sha256"));
    assertThat(first.get("content").asString() + last.get("content").asString()).isEqualTo(readme);
    for (String invalid : List.of(hit + "/", "docs//README.md", "docs/./README.md")) {
      assertThat(result(tools, "read_file", Map.of("path", invalid)).get("status").asString())
          .as(invalid)
          .isEqualTo("denied");
    }
    for (String invalid : List.of("/", ".//", "././", "././docs/", "docs//", "docs/../")) {
      assertThat(result(tools, "list_files", Map.of("path", invalid)).get("status").asString())
          .as(invalid)
          .isEqualTo("denied");
    }

    active.set(false);
    assertThatThrownBy(() -> result(tools, "search_files", Map.of("query", "构建")))
        .isInstanceOf(CancellationException.class);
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
    WorkspaceTools workspace =
        new WorkspaceTools(project, () -> true, null, WorkspaceTools.CommandMode.NONE);
    assertThat(workspace.matchesRoot(grant)).isTrue();
    List<AgentTool> tools = workspace.tools();
    assertThat(result(tools, "list_files", Map.of()).get("entries").size()).isZero();
    for (String path :
        List.of(
            "../private.txt",
            outside.toString(),
            "./../private.txt",
            "./.env",
            "./dir/private.txt",
            ".env",
            "id_rsa",
            "local.pem",
            "copy",
            "dir/private.txt",
            "alias")) {
      assertThat(result(tools, "read_file", Map.of("path", path)).get("status").asString())
          .isEqualTo("denied");
    }
    assertThat(result(tools, "list_files", Map.of("path", "./dir/")).get("status").asString())
        .isEqualTo("denied");

    Files.write(project.resolve("binary"), new byte[] {(byte) 0xc0, (byte) 0xff});
    Files.write(project.resolve("large"), new byte[1024 * 1024 + 1]);
    for (String path : List.of("binary", "large")) {
      assertThat(result(tools, "read_file", Map.of("path", path)).get("code").asString())
          .isEqualTo("invalid_text");
    }

    JsonNode search = result(tools, "search_files", Map.of("query", "private"));
    assertThat(search.get("matches").size()).isZero();
    assertThat(search.get("skipped").asInt()).isEqualTo(8);
    assertThat(
            result(tools, "search_files", Map.of("query", "outside", "path", "dir"))
                .get("status")
                .asString())
        .isEqualTo("denied");

    Files.move(project, temp.resolve("original"));
    Files.createDirectory(project);
    Files.writeString(project.resolve("README.md"), "unapproved");
    assertThat(
            new WorkspaceTools(project, () -> true, null, WorkspaceTools.CommandMode.NONE)
                .matchesRoot(grant))
        .isFalse();
    assertThat(result(tools, "read_file", Map.of("path", "README.md")).get("code").asString())
        .isEqualTo("workspace_changed");
  }

  @Test
  void searchesProjectNamesAndSourceLinesThenNarrowsAnIncompleteScan() throws IOException {
    Path docs = Files.createDirectory(temp.resolve("docs"));
    Path src = Files.createDirectory(temp.resolve("src"));
    Path generated = Files.createDirectories(temp.resolve("build/artifacts"));
    Files.writeString(generated.resolve("output"), "match.*");
    Files.writeString(temp.resolve("large.txt"), "match.*" + "x".repeat(256 * 1024));
    Files.writeString(docs.resolve("guide.md"), "match-anything\r\n" + "match.*\r\n".repeat(42));
    Files.writeString(src.resolve("match.*.txt"), "🚀".repeat(100) + "MATCH.*" + "上下文".repeat(80));
    List<AgentTool> tools =
        new WorkspaceTools(temp, () -> true, null, WorkspaceTools.CommandMode.NONE).tools();

    JsonNode first = result(tools, "search_files", Map.of("query", "Match.*"));
    assertThat(first.get("matches").size()).isEqualTo(40);
    assertThat(first.get("matches").get(0).get("path").asString()).isEqualTo("docs/guide.md");
    assertThat(first.get("matches").get(0).get("line").asInt()).isEqualTo(2);
    assertThat(first.get("nextOffset").asInt()).isEqualTo(40);
    assertThat(first.get("truncated").asBoolean()).isTrue();
    assertThat(first.get("scanLimited").asBoolean()).isFalse();

    JsonNode last =
        result(
            tools,
            "search_files",
            Map.of("query", "Match.*", "offset", first.get("nextOffset").asInt()));
    JsonNode hits = last.get("matches");
    assertThat(hits.size()).isEqualTo(4);
    assertThat(hits.get(0).get("line").asInt()).isEqualTo(42);
    assertThat(hits.get(2).get("kind").asString()).isEqualTo("name");
    assertThat(hits.get(3).get("path").asString()).isEqualTo("src/match.*.txt");
    assertThat(hits.get(3).get("snippet").asString())
        .startsWith("…")
        .contains("MATCH.*")
        .endsWith("…")
        .doesNotContain("�");
    assertThat(last.get("scannedFiles").asInt()).isEqualTo(3);
    assertThat(last.get("skipped").asInt()).isEqualTo(2);
    assertThat(last.get("truncated").asBoolean()).isFalse();

    Files.writeString(src.resolve("long.txt"), ("预算" + "线索".repeat(180) + "\n").repeat(40));
    JsonNode bounded = result(tools, "search_files", Map.of("query", "预算", "path", "src"));
    assertThat(bounded.get("nextOffset").asInt()).isBetween(1, 39);
    assertThat(bounded.toString().getBytes(StandardCharsets.UTF_8))
        .hasSizeLessThanOrEqualTo(16 * 1024);

    Path modules = Files.createDirectory(temp.resolve("modules"));
    for (int i = 0; i < 192; i++) {
      Files.createDirectory(modules.resolve("empty-" + i));
    }
    Files.writeString(
        Files.createDirectory(modules.resolve("web")).resolve("entry"), "unique clue");
    JsonNode limited = result(tools, "search_files", Map.of("query", "clue", "path", "modules"));
    assertThat(limited.get("scanLimited").asBoolean()).isTrue();
    assertThat(limited.has("nextOffset")).isFalse();
    JsonNode focused =
        result(tools, "search_files", Map.of("query", "clue", "path", "modules/web"));
    assertThat(focused.get("matches").get(0).get("path").asString()).isEqualTo("modules/web/entry");
    assertThat(focused.get("scanLimited").asBoolean()).isFalse();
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
