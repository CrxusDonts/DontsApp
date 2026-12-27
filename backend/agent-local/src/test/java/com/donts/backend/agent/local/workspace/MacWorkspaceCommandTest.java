package com.donts.backend.agent.local.workspace;

import static com.donts.backend.agent.local.workspace.WorkspaceToolsTest.call;
import static com.donts.backend.agent.local.workspace.WorkspaceToolsTest.result;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.mockStatic;

import com.donts.backend.agent.domain.approval.ApprovalState.Outcome;
import com.donts.backend.agent.local.workspace.WorkspaceTools.CommandMode;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.tool.AgentTool;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.HashMap;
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
    List<AgentTool> tools =
        new WorkspaceTools(project, () -> true, decline, CommandMode.SHELL).tools();
    assertThat(result(tools, "execute", "query", query).path("code").asString())
        .isEqualTo("invalid_input");
    assertThat(result(tools, "execute", runtime).path("code").asString())
        .isEqualTo("invalid_input");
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
    assertThat(WorkspaceTools.commandMode(project, false))
        .isEqualTo(WorkspaceTools.CommandMode.SHELL);
    List<AgentTool> tools =
        new WorkspaceTools(project, () -> true, approval, CommandMode.SHELL).tools();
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
    List<AgentTool> tools =
        new WorkspaceTools(temp, () -> true, channel, CommandMode.SHELL).tools();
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

  private static void assertStopped(Path pid) throws IOException, InterruptedException {
    long id = Long.parseLong(Files.readString(pid));
    long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(2);
    while (ProcessHandle.of(id).isPresent() && System.nanoTime() < deadline) {
      Thread.sleep(Duration.ofMillis(10));
    }
    assertThat(ProcessHandle.of(id)).isEmpty();
  }
}
