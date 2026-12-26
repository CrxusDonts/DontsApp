package com.donts.backend.desktop.workspace;

import static com.donts.backend.desktop.workspace.WorkspaceToolsTest.call;
import static com.donts.backend.desktop.workspace.WorkspaceToolsTest.result;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.mockStatic;

import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.desktop.workspace.WorkspaceTools.CommandMode;
import io.agentscope.core.tool.AgentTool;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CancellationException;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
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
  void gitAndRuntimePermissionsRequireSeparateAppShellApprovals() throws IOException {
    Path project = Files.createDirectory(temp.resolve("project"));
    List<WorkspaceRequest> proposals = new CopyOnWriteArrayList<>();
    WorkspaceApproval decline =
        request -> {
          proposals.add(request);
          return false;
        };
    Map<String, Object> query = Map.of("command", "git diff", "git_read", true);
    List<AgentTool> app =
        new WorkspaceTools(project, () -> true, decline, CommandMode.APP_SHELL).tools();
    AgentTool execute =
        app.stream().filter(tool -> "execute".equals(tool.getName())).findFirst().orElseThrow();
    assertThat(execute.getDescription())
        .contains("git_read=true", "runtime=java", "runtime=node", "node --test");
    JsonNode schema = JsonUtils.sharedMapper().valueToTree(execute.getParameters());
    JsonNode choices = JsonUtils.sharedMapper().valueToTree(List.of("java", "node"));
    assertThat(schema.at("/properties/runtime/enum")).isEqualTo(choices);
    assertThat(
            result(app, "execute", "bad", Map.of("command", "git diff", "git_read", "true"))
                .path("code")
                .asString())
        .isEqualTo("invalid_input");
    for (Object invalid : List.of(true, 2, "JAVA", " node", "npm", "/usr/bin/java")) {
      var params = Map.<String, Object>of("command", "java -version", "runtime", invalid);
      assertThat(result(app, "execute", params).path("code").asString()).isEqualTo("invalid_input");
    }
    var conflict = new HashMap<>(query);
    conflict.put("runtime", "java");
    assertThat(result(app, "execute", conflict).path("code").asString()).isEqualTo("invalid_input");
    Map<String, Object> runtime = Map.of("command", "node --test", "runtime", "node");
    for (var mode : List.of(CommandMode.SHELL, CommandMode.PIPELINE)) {
      List<AgentTool> tools = new WorkspaceTools(project, () -> true, decline, mode).tools();
      assertThat(result(tools, "execute", "query", query).path("code").asString())
          .isEqualTo("invalid_input");
      assertThat(result(tools, "execute", runtime).path("code").asString())
          .isEqualTo("invalid_input");
    }
    assertThat(proposals).isEmpty();
    assertThat(result(app, "execute", "query", query).path("status").asString())
        .isEqualTo("denied");
    List<AgentTool> next =
        new WorkspaceTools(project, () -> true, decline, CommandMode.APP_SHELL).tools();
    assertThat(
            result(next, "execute", "query", Map.of("command", "git diff"))
                .path("status")
                .asString())
        .isEqualTo("denied");
    assertThat(proposals)
        .extracting(WorkspaceRequest::shellAccess)
        .containsExactly(ShellAccess.GIT, ShellAccess.STANDARD);
    assertThat(proposals.getFirst().preview())
        .contains("只读", "索引", "历史", "作者", "提交给当前模型")
        .doesNotContain("修改或删除")
        .endsWith("git diff");
    assertThat(proposals.getLast().preview()).contains("修改或删除").endsWith("git diff");
    assertThat(proposals.getFirst().digest()).isNotEqualTo(proposals.getLast().digest());
    assertThat(result(app, "execute", runtime).path("code").asString())
        .isEqualTo("approval_denied");
    assertThat(proposals.getLast().shellAccess()).isEqualTo(ShellAccess.NODE);
    assertThat(proposals.getLast().preview())
        .contains("/bin/sh", "修改或删除", "只读", "Node.js 可执行文件", "主机名", "禁止网络")
        .endsWith("node --test");
  }

  @Test
  void approvedRuntimeBindsTheDigestAndOnlyRunsTheRequestedToolchainOnce() throws Exception {
    WorkspaceFiles files =
        new WorkspaceFiles(Files.createDirectory(temp.resolve("project")), () -> true);
    List<WorkspaceRequest> proposals = new CopyOnWriteArrayList<>();
    WorkspaceEffects effects = new WorkspaceEffects(files, proposals::add);
    MacWorkspaceCommand command = new MacWorkspaceCommand(files, effects, CommandMode.APP_SHELL);
    String script = "/bin/sh verify.sh";
    Map<String, Object> java = Map.of("command", script, "runtime", "java", "git_read", false);
    Map<String, Object> node = Map.of("command", script, "runtime", "node");
    var missing = new HashMap<>(java);
    missing.put("runtime", null);
    assertThatThrownBy(() -> command.execute("bad", missing))
        .isInstanceOf(IllegalArgumentException.class);
    assertThat(proposals).isEmpty();
    assertThat(effects.request("run", "execute", ".", script, "v", ShellAccess.JAVA).digest())
        .isNotEqualTo(
            effects.request("run", "execute", ".", script, "v", ShellAccess.NODE).digest());
    assertThat(List.of(ShellAccess.STANDARD, ShellAccess.GIT, ShellAccess.JAVA, ShellAccess.NODE))
        .extracting(ShellAccess::getCode)
        .containsExactly(0, 1, 2, 3);
    try (var client = mockStatic(MacAppShell.class)) {
      client
          .when(() -> MacAppShell.execute(files, script, 30, ShellAccess.JAVA))
          .thenReturn(Map.of("exitCode", 0, "output", "passed"));
      client
          .when(() -> MacAppShell.execute(files, script, 30, ShellAccess.NODE))
          .thenThrow(
              new WorkspaceFailure(WorkspaceFailure.DENIED, "command_runtime_unavailable", "不可用"));
      assertThat(command.execute("run", java)).containsEntry("output", "passed");
      assertThatThrownBy(() -> command.execute("run", node))
          .isInstanceOfSatisfying(
              WorkspaceFailure.class,
              error -> assertThat(error.getCode()).isEqualTo("duplicate_call"));
      assertThatThrownBy(() -> command.execute("next", node))
          .isInstanceOfSatisfying(
              WorkspaceFailure.class,
              error -> assertThat(error.getCode()).isEqualTo("command_runtime_unavailable"));
      client.verify(() -> MacAppShell.execute(files, script, 30, ShellAccess.JAVA));
      client.verify(() -> MacAppShell.execute(files, script, 30, ShellAccess.NODE));
      client.verifyNoMoreInteractions();
    }
    assertThat(proposals)
        .extracting(WorkspaceRequest::shellAccess)
        .containsExactly(ShellAccess.JAVA, ShellAccess.NODE);
    assertThat(proposals.getFirst().preview())
        .contains("/bin/sh", "修改或删除", "只读", "已签名 JDK", "javac", "运行库", "提交给当前模型")
        .endsWith(script);
  }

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
          public void recordResult(
              WorkspaceRequest request, Outcome outcome, CommandReceipt command) {
            assertThat(outcome).isNotEqualTo(Outcome.UNKNOWN);
            completed.add(request.callId() + "/" + (outcome == Outcome.SUCCESS));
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
          public void recordResult(
              WorkspaceRequest request, Outcome outcome, CommandReceipt command) {
            if (outcome == Outcome.UNKNOWN) {
              unknown.add(request.callId());
              stopped.countDown();
            }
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
    Path logs = Files.createDirectory(project.resolve("logs"));
    Files.writeString(logs.resolve("build.log"), "header\nbefore\nERROR retry\nafter\ncomplete\n");
    assertThat(command.execute("logs", Map.of("command", "ls ./logs/")))
        .containsEntry("output", "build.log\n");
    String context = "grep -n -C 1 ERROR ./logs/build.log | head -n20";
    Map<String, Object> matched = command.execute("context", Map.of("command", context));
    assertThat(matched.get("output").toString())
        .contains("before", "3:ERROR retry", "after")
        .doesNotContain("header", "complete");
    assertThat(approvals.getLast().preview()).endsWith(context);
    String sample = "tail -n +2 logs/build.log | grep -B1000 -A 1 ERROR | head -5";
    assertThat(command.execute("sample", Map.of("command", sample)))
        .containsEntry("output", "before\nERROR retry\nafter\n")
        .containsEntry("exitCode", 0);
    assertThat(approvals.getLast().preview()).endsWith(sample);
    assertThat(command.execute("recent", Map.of("command", "tail -n2 logs/build.log | head -1")))
        .containsEntry("output", "after\n");
    assertThat(command.execute("none", Map.of("command", "grep absent large.txt")))
        .containsEntry("exitCode", 1)
        .containsEntry("code", "command_failed");
    var noMatch = command.execute("no-match", Map.of("command", "grep missing large.txt | wc -l"));
    assertThat(noMatch)
        .containsEntry("exitCode", 1)
        .containsEntry("failedStage", 1)
        .containsEntry("output", "");
    assertThat(noMatch.get("message").toString()).contains("第 1 段", "退出码 1", "未匹配");
    var invalid =
        command.execute("bad-pattern", Map.of("command", "cat large.txt | grep -E '(' | wc -l"));
    assertThat(invalid)
        .containsEntry("exitCode", 2)
        .containsEntry("failedStage", 2)
        .containsEntry("output", "")
        .containsEntry("code", "command_failed");
    assertThat(invalid.get("message").toString()).contains("第 2 段", "退出码 2", "未执行");
    assertThat(invalid.get("stderr").toString()).contains("grep");
    Files.writeString(project.resolve("rows.txt"), "\n".repeat(150_000));
    var tooMuch =
        command.execute("many-lines", Map.of("command", "cat -n rows.txt | sort | wc -l"));
    assertThat(tooMuch)
        .containsEntry("failedStage", 1)
        .containsEntry("code", "command_output_limit");
    assertThat(tooMuch.get("message").toString()).contains("1 MiB");
    // 限额失败不得禁用正常的命令。末段的长输出仍按共享规则保留首尾。
    var log = command.execute("long-log", Map.of("command", "cat large.txt"));
    assertThat(log.get("output").toString()).contains("已省略").hasSizeLessThan(17000);
    assertThat(command.execute("dash", Map.of("command", "grep -e -in large.txt")))
        .containsEntry("exitCode", 1);
    int confirmed = approvals.size();
    for (String rejected :
        List.of(
            "ls -la",
            "cat ../neighbor",
            "cat .env",
            "cat /etc/passwd",
            "cat large.txt; ls",
            "cat large.txt | sh",
            "grep -f ../neighbor large.txt",
            "grep -in large.txt",
            "grep -C 1001 ERROR logs/build.log",
            "grep -B1001 ERROR logs/build.log",
            "grep -nA -1 ERROR logs/build.log",
            "grep -C 2 logs/build.log",
            "grep -A 2 -f large.txt logs/build.log",
            "head -n +2 logs/build.log",
            "head -1000000 logs/build.log",
            "tail -n +0 logs/build.log",
            "tail -n2 large.txt logs/build.log",
            "tail -f logs/build.log",
            "ls ./logs//",
            "cat ./logs/../large.txt",
            "cat large.txt | grep -E",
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
    assertThatThrownBy(
            () -> command.execute("missing", Map.of("command", "grep -in todo absent.txt")))
        .isInstanceOf(java.nio.file.NoSuchFileException.class);
    assertThat(approvals).hasSize(confirmed);
    assertThat(project.resolve("hacked")).doesNotExist();
    assertThat(Files.readString(privateFile)).isEqualTo("not for this app");
  }

  @Test
  void onlyTheSelectedVersionCanFeedTextCommandsAfterApproval() throws Exception {
    Path project = Files.createDirectory(temp.resolve("project"));
    Path note = Files.writeString(project.resolve("notes.txt"), "old");
    AtomicBoolean active = new AtomicBoolean(true);
    WorkspaceFiles files = new WorkspaceFiles(project, active::get);
    List<Boolean> completed = new CopyOnWriteArrayList<>();
    WorkspaceApproval channel =
        new WorkspaceApproval() {
          @Override
          public boolean confirm(WorkspaceRequest request) {
            try {
              switch (request.callId()) {
                case "edit" -> Files.writeString(note, "changed while waiting");
                case "replace" -> {
                  Files.move(note, project.resolve("original"));
                  Files.writeString(note, "changed while waiting");
                }
                case "list" -> Files.writeString(project.resolve("unapproved.txt"), "new");
                case "cancel" -> active.set(false);
                default -> {}
              }
            } catch (IOException failure) {
              throw new UncheckedIOException(failure);
            }
            return true;
          }

          @Override
          public void recordResult(
              WorkspaceRequest request, Outcome outcome, CommandReceipt command) {
            assertThat(outcome).isNotEqualTo(Outcome.UNKNOWN);
            completed.add(outcome == Outcome.SUCCESS);
          }
        };
    MacWorkspaceCommand command =
        new MacWorkspaceCommand(
            files, new WorkspaceEffects(files, channel), WorkspaceTools.CommandMode.PIPELINE);
    for (String id : List.of("edit", "replace", "list")) {
      String request = id.equals("list") ? "ls | wc -l" : "cat notes.txt | head -n 1";
      assertThatThrownBy(() -> command.execute(id, Map.of("command", request)))
          .isInstanceOfSatisfying(
              WorkspaceFailure.class,
              failure -> assertThat(failure.getCode()).isEqualTo("workspace_changed"));
    }
    assertThat(command.execute("renew", Map.of("command", "cat notes.txt")))
        .containsEntry("output", "changed while waiting")
        .containsEntry("exitCode", 0);
    MacTextPipeline pipeline = MacTextPipeline.parse("cat notes.txt | wc -l");
    assertThat(pipeline.execute(files, 0, pipeline.version(files)))
        .containsEntry("code", "command_timeout")
        .containsEntry("failedStage", 1)
        .doesNotContainKey("exitCode");
    assertThatThrownBy(() -> command.execute("cancel", Map.of("command", "cat notes.txt | wc -l")))
        .isInstanceOf(CancellationException.class);
    assertThat(completed).containsExactly(false, false, false, true, false);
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
