package com.donts.backend.agent.local.workspace;

import java.io.DataOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.time.Duration;
import java.util.Map;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** 签名应用的管道适配器。只启动随当前执行器交付的客户端，不接受 IPC 指定的二进制路径。 */
final class MacAppShell {
  /** 启动时验证固定脚本确实在受限的工作目录中运行，不读用户文件、不写入任何内容。 */
  private static final String PROBE =
      "test -r /bin/sh && test ! -r /usr/bin/sandbox-exec && test ! -w .. && printf ready";

  /** XPC 客户端有独立的状态管道，Shell 标准输出与错误都无法伪造该退出码。 */
  private static final Pattern EXIT = Pattern.compile("exit=([0-9]{1,3})\\n");

  /** 执行超时由服务端独立判断。外层为启动、销毁与回执保留一个有界窗口。 */
  private static final int GRACE_SECONDS = 3;

  private MacAppShell() {}

  static boolean available(WorkspaceFiles files) throws InterruptedException {
    try {
      Map<String, Object> result = execute(files, PROBE, 2, ShellAccess.STANDARD);
      return Integer.valueOf(0).equals(result.get("exitCode"))
          && "ready".equals(result.get("output"));
    } catch (IOException | UnsupportedOperationException | SecurityException unavailable) {
      if (Thread.interrupted()) {
        throw new InterruptedException();
      }
      return false;
    }
  }

  private static Path client() throws IOException {
    String binary = ProcessHandle.current().info().command().orElseThrow(MacAppShell::unavailable);
    Path agent = Path.of(binary).toRealPath();
    if (!agent.endsWith("Contents/Helpers/donts-agent.app/Contents/MacOS/donts-agent")) {
      throw unavailable();
    }
    Path executable =
        agent.resolveSibling("../../../DontsShell.app/Contents/MacOS/DontsShell").normalize();
    if (!executable.toRealPath().equals(executable)
        || !Files.isExecutable(executable)
        || !Files.isRegularFile(executable, LinkOption.NOFOLLOW_LINKS)) {
      throw unavailable();
    }
    return executable;
  }

  private static WorkspaceFailure unavailable() {
    return new WorkspaceFailure(
        WorkspaceFailure.DENIED, "command_unavailable", "受限 Shell 不可用。请检查应用和项目授权，不能改用其他方式重试。");
  }

  /** 只有审批后的实际操作和固定探针可以调用。每项新建连接，绝不在客户端断开后重发。 */
  static Map<String, Object> execute(
      WorkspaceFiles files, String command, int seconds, ShellAccess access) throws IOException {
    ProcessBuilder builder = new ProcessBuilder(client().toString());
    builder.directory(files.getRoot().toFile());
    builder.environment().clear();
    builder.environment().put("PATH", "/usr/bin:/bin");
    builder.environment().put("LANG", "en_US.UTF-8");
    Map<String, Object> ids = MacWorkspaceCommand.identity(files);
    files.requireActive();
    Process process = builder.start();
    FutureTask<String> output =
        new FutureTask<>(() -> MacWorkspaceCommand.capture(process.getInputStream()));
    try {
      Thread.ofVirtual().name("app-shell-output").start(output);
      DataOutputStream sink = new DataOutputStream(process.getOutputStream());
      sink.writeLong(((Number) ids.get("dev")).longValue());
      sink.writeLong(((Number) ids.get("ino")).longValue());
      sink.writeInt(seconds);
      sink.writeInt(access.getCode());
      write(sink, files.getRoot().toString());
      write(sink, command);
      // 写端保持到命令退出。EOF 使客户端撤销本次请求并等待服务清理进程组。
      files.requireActive();
      sink.flush();
      long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(seconds + GRACE_SECONDS);
      while (!process.waitFor(Duration.ofMillis(40))) {
        files.requireActive();
        if (System.nanoTime() >= deadline) {
          throw MacWorkspaceCommand.timeout();
        }
      }
      int code = status(process);
      files.verifyDirectory(null, files.getRootKey());
      return MacWorkspaceCommand.result(code, output.get(2, TimeUnit.SECONDS));
    } catch (InterruptedException interrupted) {
      Thread.currentThread().interrupt();
      throw WorkspaceFailure.unknown();
    } catch (WorkspaceFailure failure) {
      if (WorkspaceFailure.UNKNOWN.equals(failure.getStatus())
          || WorkspaceFailure.DENIED.equals(failure.getStatus())) {
        throw failure;
      }
      throw WorkspaceFailure.unknown();
    } catch (ExecutionException | TimeoutException | IOException | RuntimeException uncertain) {
      throw WorkspaceFailure.unknown();
    } finally {
      cancelAndWait(process);
      output.cancel(true);
    }
  }

  /** 持有项目锁时完成正常撤销。客户端或服务失联时有界退出，操作仍按结果未知处理。 */
  private static void cancelAndWait(Process process) {
    if (!process.isAlive()) {
      return;
    }
    boolean interrupted = Thread.interrupted();
    try {
      process.getOutputStream().close();
      long end = System.nanoTime() + TimeUnit.SECONDS.toNanos(GRACE_SECONDS);
      while (process.isAlive()) {
        long remaining = end - System.nanoTime();
        if (remaining <= 0) {
          break;
        }
        try {
          process.waitFor(remaining, TimeUnit.NANOSECONDS);
        } catch (InterruptedException again) {
          interrupted = true;
        }
      }
    } catch (IOException disconnected) {
      // 断开连接也会触发服务端撤销。
    } finally {
      if (process.isAlive()) {
        process.destroyForcibly();
      }
      if (interrupted) {
        Thread.currentThread().interrupt();
      }
    }
  }

  private static void write(DataOutputStream sink, String value) throws IOException {
    byte[] data = value.getBytes(StandardCharsets.UTF_8);
    sink.writeInt(data.length);
    sink.write(data);
  }

  private static int status(Process client) throws IOException {
    switch (client.exitValue()) {
      case 0 -> {
        String control =
            new String(client.getErrorStream().readNBytes(128), StandardCharsets.US_ASCII);
        Matcher match = EXIT.matcher(control);
        if (match.matches()) {
          int code = Integer.parseInt(match.group(1));
          if (code <= 255) {
            return code;
          }
        }
        throw WorkspaceFailure.unknown();
      }
      case 65, 66, 67, 68, 70, 73 -> throw unavailable();
      case 72 -> throw MacWorkspaceCommand.timeout();
      case 76 ->
          throw new WorkspaceFailure(
              WorkspaceFailure.DENIED,
              "command_git_unavailable",
              "Git 只读查询需要 Apple 命令行工具和包含正常 .git 目录的项目根。不会改用普通命令执行。");
      case 77 ->
          throw new WorkspaceFailure(
              WorkspaceFailure.DENIED,
              "command_runtime_unavailable",
              "所选本机工具链不可用。请核对安装位置和签名，不得改用普通 Shell 或其他工具链重试。");
      default -> throw WorkspaceFailure.unknown();
    }
  }
}
