package com.donts.backend.desktop.workspace;

import static com.donts.backend.desktop.workspace.WorkspaceToolsTest.call;
import static com.donts.backend.desktop.workspace.WorkspaceToolsTest.result;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import io.agentscope.core.tool.AgentTool;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledOnOs;
import org.junit.jupiter.api.condition.OS;
import org.junit.jupiter.api.io.TempDir;
import reactor.core.Disposable;
import tools.jackson.databind.JsonNode;

@EnabledOnOs(OS.MAC)
class MacWorkspaceCommandTest {
  @TempDir Path temp;

  @Test
  void runsOnlyAnApprovedProjectCommandWithACleanEnvironmentAndNoSiblingAccess()
      throws IOException {
    Path project = Files.createDirectories(temp.resolve(".local/project with spaces"));
    Path sibling = Files.writeString(project.resolveSibling("outside"), "external");
    Files.writeString(project.resolve(".env"), "private");
    Files.writeString(project.resolve("Credentials.json"), "credentials");
    Files.createSymbolicLink(project.resolve("alias"), sibling);
    List<WorkspaceRequest> proposals = new CopyOnWriteArrayList<>();
    List<String> completed = new CopyOnWriteArrayList<>();
    WorkspaceApproval approval =
        new WorkspaceApproval() {
          @Override
          public boolean confirm(WorkspaceRequest request) {
            proposals.add(request);
            return !request.callId().equals("denied");
          }

          @Override
          public void completed(WorkspaceRequest request, boolean success) {
            completed.add(request.callId() + "/" + success);
          }
        };
    assertThat(WorkspaceTools.commandMode(project)).isEqualTo(WorkspaceTools.CommandMode.SHELL);
    List<AgentTool> tools = new WorkspaceTools(project, () -> true, approval).tools();
    String script =
        """
        test "$HOME" = "$PWD" && test "$PATH" = /usr/bin:/bin || exit 11
        test -z "$WORKSPACE_INHERITED_TEST_VALUE$USER" || exit 12
        test ! -r .env && test ! -r Credentials.json && test ! -r alias || exit 13
        test ! -r ../outside && test ! -w ../outside || exit 14
        printf 'approved' >report
        cat report
        """;
    Map<String, Object> args = Map.of("command", script, "timeout_seconds", 5);
    assertThat(result(tools, "execute", "denied", args).get("status").asString())
        .isEqualTo("denied");
    assertThat(project.resolve("report")).doesNotExist();
    JsonNode success = result(tools, "execute", "approved", args);
    assertThat(success.get("exitCode").asInt()).isZero();
    assertThat(success.get("output").asString()).isEqualTo("approved");
    assertThat(Files.readString(project.resolve("report"))).isEqualTo("approved");
    assertThat(Files.readString(sibling)).isEqualTo("external");
    assertThat(proposals.getLast().preview()).contains("禁止网络", "5 秒").endsWith(script);
    assertThat(result(tools, "execute", "approved", args).get("code").asString())
        .isEqualTo("duplicate_call");

    JsonNode failed =
        result(tools, "execute", "failed", Map.of("command", "printf shown >&2; exit 7"));
    assertThat(failed.get("exitCode").asInt()).isEqualTo(7);
    assertThat(failed.get("output").asString()).isEqualTo("shown");
    assertThat(completed).containsExactly("approved/true", "failed/false");
    assertThat(result(tools, "execute", Map.of("command", "printf x\u202e")).get("code").asString())
        .isEqualTo("invalid_input");
    assertThat(proposals).hasSize(3);

    JsonNode longLog =
        result(
            tools,
            "execute",
            "log",
            Map.of(
                "command",
                "printf first; /usr/bin/yes sample | /usr/bin/head -n 180000; printf last"));
    String output = longLog.get("output").asString();
    assertThat(output).startsWith("first").contains("已省略", "last").hasSizeLessThan(17000);
  }

  @Test
  void stopsForegroundAndBackgroundJobsOnTimeoutAndCancellationWithoutRetrying() throws Exception {
    List<String> unknown = new CopyOnWriteArrayList<>();
    CountDownLatch stopped = new CountDownLatch(2);
    WorkspaceApproval channel =
        new WorkspaceApproval() {
          @Override
          public boolean confirm(WorkspaceRequest request) {
            return true;
          }

          @Override
          public void unknown(WorkspaceRequest request) {
            unknown.add(request.callId());
            stopped.countDown();
          }
        };
    List<AgentTool> tools = new WorkspaceTools(temp, () -> true, channel).tools();
    String sleep = "sleep 20 & printf '%s' \"$!\" > ";
    Map<String, Object> slow = Map.of("command", sleep + "timeout.pid; wait", "timeout_seconds", 1);
    JsonNode timed = result(tools, "execute", "timeout", slow);
    assertThat(timed.get("code").asString()).isEqualTo("command_timeout");
    assertThat(timed.get("status").asString()).isEqualTo("unknown");
    assertStopped(temp.resolve("timeout.pid"));
    assertThat(result(tools, "execute", "timeout", slow).get("code").asString())
        .isEqualTo("duplicate_call");

    Map<String, Object> pending = Map.of("command", sleep + "cancel.pid; wait");
    Disposable call = call(tools, "execute", "cancel", pending).subscribe();
    Path pid = temp.resolve("cancel.pid");
    long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
    while (!Files.exists(pid) && System.nanoTime() < deadline) {
      Thread.sleep(Duration.ofMillis(10));
    }
    call.dispose();
    assertThat(stopped.await(5, TimeUnit.SECONDS)).isTrue();
    assertStopped(pid);
    assertThat(unknown).containsExactly("timeout", "cancel");

    JsonNode background =
        result(
            tools,
            "execute",
            "background",
            Map.of("command", "sleep 20 >/dev/null 2>&1 & printf '%s' \"$!\" > detached.pid"));
    assertThat(background.get("exitCode").asInt()).isZero();
    assertStopped(temp.resolve("detached.pid"));
  }

  @Test
  void signedAppExecutesOnlyApprovedTextPipelinesAndNeverHandsPathsToUtilities() throws Exception {
    Path project = Files.createDirectory(temp.resolve("project"));
    Files.writeString(project.resolve("待办 笔记.txt"), "skip\nTODO 苹果\nTODO 梨\n");
    Files.writeString(project.resolve("large.txt"), "abcdefghijk\n".repeat(80_000));
    Files.writeString(project.resolve(".env"), "hidden");
    Path privateFile = Files.writeString(temp.resolve("neighbor"), "not for this app");
    Files.createSymbolicLink(project.resolve("alias"), privateFile);
    Files.createLink(project.resolve("hardlink"), privateFile);
    WorkspaceFiles files = new WorkspaceFiles(project, () -> true);
    assertThat(MacTextPipeline.available(files)).isTrue();
    List<WorkspaceRequest> approvals = new CopyOnWriteArrayList<>();
    WorkspaceEffects effects =
        new WorkspaceEffects(
            files,
            request -> {
              approvals.add(request);
              return !request.callId().equals("no");
            });
    MacWorkspaceCommand command =
        new MacWorkspaceCommand(files, effects, WorkspaceTools.CommandMode.PIPELINE);
    String script = "grep -in 'todo' '待办 笔记.txt' | head -n 1";
    Map<String, Object> input = Map.of("command", script);
    assertThatThrownBy(() -> command.execute("no", input))
        .isInstanceOf(WorkspaceFailure.class)
        .hasMessageContaining("未批准");
    assertThat(command.execute("yes", input))
        .containsEntry("output", "2:TODO 苹果\n")
        .containsEntry("exitCode", 0);
    assertThat(approvals.getLast().preview()).endsWith(script).contains("只读");
    assertThatThrownBy(() -> command.execute("yes", input)).hasMessageContaining("不会重新执行");
    assertThat(
            command
                .execute("list", Map.of("command", "ls | sort | wc -l"))
                .get("output")
                .toString()
                .strip())
        .isEqualTo("2");
    assertThat(command.execute("head", Map.of("command", "cat large.txt | head -n 1")))
        .containsEntry("output", "abcdefghijk\n")
        .containsEntry("exitCode", 0);
    assertThat(command.execute("none", Map.of("command", "grep absent large.txt")))
        .containsEntry("exitCode", 1)
        .containsEntry("code", "command_failed");
    int confirmed = approvals.size();
    for (String rejected :
        List.of(
            "cat ../neighbor",
            "cat .env",
            "cat /etc/passwd",
            "cat large.txt; ls",
            "cat large.txt | sh",
            "grep -f ../neighbor large.txt",
            "sort -o hacked large.txt",
            "cat large.txt | uniq hacked",
            "grep -r any large.txt",
            "cat large.txt > hacked",
            "cat large.txt | head -n 1 | cat ../neighbor",
            "cat $(echo large.txt)",
            "cat large.txt\nls")) {
      assertThatThrownBy(() -> command.execute("bad", Map.of("command", rejected)))
          .as(rejected)
          .isInstanceOf(WorkspaceFailure.class);
    }
    assertThat(approvals).hasSize(confirmed);
    for (String path : List.of("alias", "hardlink")) {
      assertThatThrownBy(() -> command.execute(path, Map.of("command", "cat " + path)))
          .isInstanceOf(WorkspaceFailure.class)
          .hasMessageContaining("链接");
    }
    assertThat(project.resolve("hacked")).doesNotExist();
    assertThat(Files.readString(privateFile)).isEqualTo("not for this app");
  }

  private static void assertStopped(Path pid) throws IOException, InterruptedException {
    long id = Long.parseLong(Files.readString(pid));
    long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(2);
    while (ProcessHandle.of(id).isPresent() && System.nanoTime() < deadline) {
      Thread.sleep(Duration.ofMillis(10));
    }
    assertThat(ProcessHandle.of(id)).isEmpty();
  }
}
