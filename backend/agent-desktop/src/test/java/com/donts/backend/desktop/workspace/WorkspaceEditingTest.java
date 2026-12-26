package com.donts.backend.desktop.workspace;

import static com.donts.backend.desktop.workspace.WorkspaceToolsTest.call;
import static com.donts.backend.desktop.workspace.WorkspaceToolsTest.result;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import io.agentscope.core.tool.AgentTool;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.PosixFilePermissions;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import reactor.core.Disposable;
import tools.jackson.databind.JsonNode;

class WorkspaceEditingTest {
  @TempDir Path root;

  @Test
  void createsAndRevisesReleaseNotesWithOneDecisionPerChange() throws IOException {
    List<WorkspaceRequest> approvals = new CopyOnWriteArrayList<>();
    List<AgentTool> tools =
        new WorkspaceTools(
                root,
                () -> true,
                request -> approvals.add(request) && !request.callId().equals("decline"),
                false)
            .tools();
    assertThat(tools)
        .extracting(AgentTool::getName)
        .containsExactly("list_files", "read_file", "write_file", "edit_file");
    Map<String, Object> write = Map.of("path", "notes.txt", "content", "标题🚀\n修订 A\n修订 B\n");
    Path file = root.resolve("notes.txt");
    assertThat(result(tools, "write_file", "decline", write).get("status").asString())
        .isEqualTo("denied");
    assertThat(file).doesNotExist();
    assertThat(result(tools, "write_file", "create", write).get("status").asString())
        .isEqualTo("ok");
    assertThat(result(tools, "write_file", write).get("code").asString())
        .isEqualTo("already_exists");
    assertThat(approvals.getLast().preview()).contains("标题🚀");
    assertThat(approvals.getLast().digest()).hasSize(64);
    assertThat(approvals.getLast().toString()).doesNotContain("标题");
    assertThat(Files.readString(file)).isEqualTo(write.get("content"));

    Files.setPosixFilePermissions(file, PosixFilePermissions.fromString("rwxr-x---"));
    Map<String, Object> ambiguous =
        Map.of("path", "notes.txt", "old_string", "修订", "new_string", "定稿");
    Map<String, Object> edit =
        Map.of("path", "notes.txt", "old_string", "修订 B", "new_string", "定稿 B");
    assertThat(result(tools, "edit_file", ambiguous).get("code").asString())
        .isEqualTo("match_not_unique");
    assertThat(approvals).hasSize(2);
    Files.writeString(file, "协作者的内容\n修订 B\n");
    assertThat(result(tools, "edit_file", edit).get("code").asString())
        .isEqualTo("workspace_changed");
    JsonNode read = result(tools, "read_file", Map.of("path", "notes.txt"));
    JsonNode edited = result(tools, "edit_file", "edit", edit);
    assertThat(edited.get("status").asString()).isEqualTo("ok");
    assertThat(edited.get("sha256")).isNotEqualTo(read.get("sha256"));
    assertThat(approvals.getLast().preview()).contains("- 修订 B", "+ 定稿 B");
    assertThat(approvals).hasSize(3);
    assertThat(Files.readString(file)).isEqualTo("协作者的内容\n定稿 B\n");
    assertThat(PosixFilePermissions.toString(Files.getPosixFilePermissions(file)))
        .isEqualTo("rwxr-x---");
    assertThat(root)
        .isDirectoryContaining("glob:**/notes.txt")
        .isDirectoryNotContaining("glob:**/.donts-stage-*");
  }

  @Test
  void rejectsRacingApprovalAfterAnotherConversationWritesOrTheDirectoryIsReplaced()
      throws Exception {
    Path project = Files.createDirectory(root.resolve("project"));
    Path docs = Files.createDirectory(project.resolve("docs"));
    Path file = Files.writeString(docs.resolve("task"), "todo");
    CountDownLatch waiting = new CountDownLatch(1);
    CountDownLatch proceed = new CountDownLatch(1);
    WorkspaceApproval gate =
        request -> {
          waiting.countDown();
          return proceed.await(5, TimeUnit.SECONDS);
        };
    List<AgentTool> held = new WorkspaceTools(project, () -> true, gate, false).tools();
    List<AgentTool> fast = new WorkspaceTools(project, () -> true, request -> true, false).tools();
    Map<String, Object> edit =
        Map.of("path", "docs/task", "old_string", "todo", "new_string", "done");
    var first = call(held, "edit_file", "slow", edit).toFuture();
    assertThat(waiting.await(5, TimeUnit.SECONDS)).isTrue();
    assertThat(result(fast, "edit_file", edit).get("status").asString()).isEqualTo("ok");
    proceed.countDown();
    assertThat(first.get(5, TimeUnit.SECONDS).getOutput().getFirst().toString())
        .contains("workspace_changed");
    assertThat(Files.readString(file)).isEqualTo("done");

    Path external = Files.createDirectory(root.resolve("outside"));
    Path secret = Files.writeString(external.resolve("task"), "done");
    WorkspaceApproval swap =
        request -> {
          try {
            Files.move(docs, project.resolve("original"));
            Files.createSymbolicLink(docs, external);
            return true;
          } catch (IOException failure) {
            throw new AssertionError(failure);
          }
        };
    List<AgentTool> tools = new WorkspaceTools(project, () -> true, swap, false).tools();
    Map<String, Object> replacement =
        Map.of("path", "docs/task", "old_string", "done", "new_string", "replaced");
    assertThat(result(tools, "edit_file", replacement).get("status").asString())
        .isEqualTo("denied");
    assertThat(Files.readString(secret)).isEqualTo("done");
    assertThat(Files.readString(project.resolve("original/task"))).isEqualTo("done");
    assertThat(
            result(tools, "write_file", Map.of("path", "docs/extra", "content", "no"))
                .get("status")
                .asString())
        .isEqualTo("denied");
    assertThat(external.resolve("extra")).doesNotExist();
  }

  @Test
  void cancelsAnApprovalAndDoesNotRepeatAnUnacknowledgedWrite() throws Exception {
    CountDownLatch waiting = new CountDownLatch(1);
    CountDownLatch interrupted = new CountDownLatch(1);
    List<WorkspaceRequest> unknown = new CopyOnWriteArrayList<>();
    WorkspaceApproval channel =
        new WorkspaceApproval() {
          @Override
          public boolean confirm(WorkspaceRequest request) throws InterruptedException {
            if (request.callId().equals("wait")) {
              waiting.countDown();
              try {
                Thread.sleep(Duration.ofSeconds(15));
              } finally {
                interrupted.countDown();
              }
            }
            return true;
          }

          @Override
          public void completed(WorkspaceRequest request) {
            throw new IllegalStateException("synthetic receipt failure");
          }

          @Override
          public void unknown(WorkspaceRequest request) {
            unknown.add(request);
          }
        };
    List<AgentTool> tools = new WorkspaceTools(root, () -> true, channel, false).tools();
    Map<String, Object> write = Map.of("path", "memo", "content", "approved");
    Disposable pending = call(tools, "write_file", "wait", write).subscribe();
    assertThat(waiting.await(5, TimeUnit.SECONDS)).isTrue();
    pending.dispose();
    assertThat(interrupted.await(3, TimeUnit.SECONDS)).isTrue();
    assertThat(root.resolve("memo")).doesNotExist();

    assertThat(result(tools, "write_file", "lost", write).get("status").asString())
        .isEqualTo("unknown");
    assertThat(unknown).extracting(WorkspaceRequest::callId).containsExactly("lost");
    assertThat(Files.readString(root.resolve("memo"))).isEqualTo("approved");
    Map<String, Object> replay = Map.of("path", "other", "content", "repeat");
    assertThat(result(tools, "write_file", "lost", replay).get("code").asString())
        .isEqualTo("duplicate_call");
    assertThat(root.resolve("other")).doesNotExist();
    Path internal = Files.createDirectories(root.resolve("private/state"));
    assertThatThrownBy(() -> WorkspaceTools.validateRoot(root, internal))
        .isInstanceOf(IllegalArgumentException.class);
    assertThatThrownBy(() -> WorkspaceTools.validateRoot(internal, internal.getParent()))
        .isInstanceOf(IllegalArgumentException.class);
  }
}
