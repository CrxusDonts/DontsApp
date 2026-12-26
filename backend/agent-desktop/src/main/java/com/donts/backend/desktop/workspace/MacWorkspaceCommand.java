package com.donts.backend.desktop.workspace;

import com.donts.backend.agent.application.execution.tool.ToolInputSchema;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.context.BoundedToolOutput;
import com.donts.backend.desktop.workspace.WorkspaceTools.CommandMode;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.time.Duration;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.regex.Pattern;
import lombok.RequiredArgsConstructor;
import org.apache.commons.lang3.SystemUtils;

/** 本机命令仅在 macOS 隔离探针成功时提供。隔离失败时绝不回退到普通 shell。 */
@RequiredArgsConstructor
final class MacWorkspaceCommand {
  /** 单次完整命令上限，不接受截断预览。 */
  static final int MAX_CHARS = 4096;

  /** 即使用户批准，仍要求命令有限时退出。 */
  static final int MAX_SECONDS = 120;

  /** 不从工作区或继承的 PATH 寻找隔离器。 */
  private static final String SANDBOX = "/usr/bin/sandbox-exec";

  /** macOS 系统 Perl 只负责建立单独的进程组并核对当前目录。 */
  private static final String PERL = "/usr/bin/perl";

  /** 固定入口不拼接模型或文件名，命令只作为 sandbox-exec 的独立 argv 传入。 */
  private static final String SESSION =
      """
      my ($dev, $ino) = splice(@ARGV, 0, 2);
      my @dir = stat(".");
      exit 125 unless @dir && $dir[0] == $dev && $dir[1] == $ino;
      defined POSIX::setsid() or exit 125;
      exec @ARGV or exit 125;
      """;

  /** 默认拒绝包括网络在内的访问，只允许系统程序与运行库，以及获准工作区中的普通路径。 */
  private static final String POLICY =
      """
      (version 1)
      (deny default)
      (allow process-exec process-fork)
      (allow file-read* (literal "/") (literal "/private/var/select/sh")
        (subpath "/bin") (subpath "/usr/bin") (subpath "/usr/lib")
        (subpath "/System/Library") (literal "/dev/null"))
      (allow file-read* file-write* (subpath (param "ROOT")))
      (allow file-write* (literal "/dev/null"))
      (deny file-read* file-write* (regex (param "PRIVATE")))
      (deny file-write-unlink (literal (param "ROOT")))
      (deny file-read* (literal "/usr/bin/sandbox-exec"))
      """;

  /** 当前任务的目录与授权。 */
  private final WorkspaceFiles files;

  /** 单次审批与操作回执。 */
  private final WorkspaceEffects effects;

  /** 实际探针选中的命令能力，同一次审批不会在两种执行方式之间重试。 */
  private final CommandMode mode;

  static CommandMode detect(WorkspaceFiles files, boolean app) {
    if (!SystemUtils.IS_OS_MAC_OSX) {
      return CommandMode.NONE;
    }
    try {
      if (app && MacAppShell.available(files)) {
        return CommandMode.APP_SHELL;
      }
      if (!app && shellAvailable(files)) {
        return CommandMode.SHELL;
      }
      if (MacTextPipeline.available(files)) {
        return CommandMode.PIPELINE;
      }
    } catch (InterruptedException interrupted) {
      Thread.currentThread().interrupt();
    } catch (IOException | UnsupportedOperationException | SecurityException unavailable) {
      return CommandMode.NONE;
    }
    return CommandMode.NONE;
  }

  private static boolean shellAvailable(WorkspaceFiles files) {
    if (!Files.isExecutable(Path.of(SANDBOX)) || !Files.isExecutable(Path.of(PERL))) {
      return false;
    }
    // 签名 App 可能已受另一层沙箱限制。运行固定无副作用探针，不能仅凭可执行文件存在就宣告支持。
    try {
      ProcessBuilder probe =
          builder(files, "test -r /bin/sh && test ! -r /usr/bin/sandbox-exec && printf ready");
      probe.redirectError(ProcessBuilder.Redirect.DISCARD);
      Process process = probe.start();
      try {
        return process.waitFor(Duration.ofSeconds(2))
            && process.exitValue() == 0
            && new String(process.getInputStream().readNBytes(6), StandardCharsets.UTF_8)
                .equals("ready");
      } finally {
        if (process.isAlive()) {
          process.destroyForcibly();
        }
      }
    } catch (IOException | UnsupportedOperationException | SecurityException unavailable) {
      return false;
    } catch (InterruptedException interrupted) {
      Thread.currentThread().interrupt();
      return false;
    }
  }

  static String description(CommandMode mode) {
    String tools =
        mode == CommandMode.APP_SHELL
            ? "系统工具及已安装的 Apple 命令行工具（make、clang、python3）。临时 HOME 与 TMPDIR 每次重建。"
                + "只有用户需要 Git 状态、差异或历史时才设置 git_read=true 并单独请求批准。"
                + "此时整个项目只读，可在普通仓库根目录执行 git status --short、git diff、git log。"
                + "不使用仓库配置和钩子，忽略规则及隐藏文件的结果可能不完整。"
                + "使用 java、javac 必须设置 runtime=java（标准系统或用户 JDK 目录）。"
                + "使用 node、node --test 必须设置 runtime=node（NVM 或官方安装包）。"
                + "工具链须单次批准，仍可修改或删除项目文件，不能与 git_read=true 同用。"
                + "不提供 Maven、npm 或全局用户缓存。工具链不可用时请告知用户，不要切换模式重试。"
            : "仅系统自带命令和运行库。";
    return "逐条经用户批准，在本机项目根目录执行 /bin/sh 脚本，支持循环、管道、重定向及项目脚本。"
        + tools
        + "普通模式可读写或删除项目文件，不能读取 .git。不能联网或读取其他隐藏项和敏感路径。不加载用户环境。默认 30 秒，最长 120 秒。";
  }

  Map<String, Object> execute(String id, Map<String, Object> args)
      throws IOException, InterruptedException {
    if (!(args.get("command") instanceof String command)
        || command.isBlank()
        || command.length() > MAX_CHARS
        || command.codePoints().anyMatch(MacWorkspaceCommand::invisible)) {
      throw new IllegalArgumentException("命令必须是可完整预览的普通文本。");
    }
    int timeout = ToolInputSchema.integer(args, "timeout_seconds", 30, 1, MAX_SECONDS);
    ShellAccess access = ShellAccess.parse(mode, args);
    if (mode == CommandMode.PIPELINE) {
      MacTextPipeline pipeline = MacTextPipeline.parse(command);
      String version = pipeline.version(files);
      String details =
          "仅此次允许本机系统工具处理项目文本。命令只读，不运行脚本，不联网。输出会提交给当前模型。" + "限时 " + timeout + " 秒。\n\n" + command;
      WorkspaceRequest text =
          effects.request(id, AgentToolNames.EXECUTE, ".", details, "pipeline-v2/" + version);
      return effects.run(text, () -> pipeline.execute(files, timeout, version));
    }
    if (mode != CommandMode.SHELL && mode != CommandMode.APP_SHELL) {
      throw WorkspaceFailure.denied();
    }
    boolean app = mode == CommandMode.APP_SHELL;
    String limits = app ? "可用系统工具、Apple 命令行工具和独立临时目录。" : "工作区外仅允许系统工具与运行库。";
    String preview =
        permission(access)
            + "禁止网络，不读取用户环境。"
            + limits
            + "命令输出会提交给当前模型。"
            + "限时 "
            + timeout
            + (access == ShellAccess.GIT ? " 秒。\n\n" : " 秒，取消或超时不会回滚已有变更。\n\n")
            + command;
    WorkspaceRequest request =
        effects.request(
            id, AgentToolNames.EXECUTE, ".", preview, app ? "xpc-shell-v2" : POLICY, access);
    return effects.run(
        request,
        () -> app ? MacAppShell.execute(files, command, timeout, access) : run(command, timeout));
  }

  private static String permission(ShellAccess access) {
    String writable = "仅此次允许在本机工作区执行 /bin/sh 命令，可读取、修改或删除项目文件。";
    return switch (access) {
      case STANDARD -> writable;
      case GIT ->
          "仅此次允许 /bin/sh 只读访问项目和 Git 索引、历史与作者信息。历史可能包含已删除的敏感内容。" + "不加载仓库配置与钩子，忽略规则和隐藏文件的结果可能不完整。";
      case JAVA -> writable + "额外只读访问系统或用户标准目录中的已签名 JDK 工具（java、javac）和必要运行库。不提供 Maven 或全局用户缓存。";
      case NODE ->
          writable + "额外只读访问 NVM 或官方安装包中的 Node.js 可执行文件。Node.js 可读取主机名等系统信息。不提供 npm 或全局用户缓存。";
    };
  }

  private static boolean invisible(int c) {
    return (Character.isISOControl(c) && c != '\n' && c != '\t')
        || Character.getType(c) == Character.FORMAT
        || Character.getType(c) == Character.SURROGATE
        || c == 0x2028
        || c == 0x2029;
  }

  static Map<String, Object> identity(WorkspaceFiles files) throws IOException {
    Path root = files.getRoot();
    Map<String, Object> ids =
        Files.readAttributes(root, "unix:dev,ino,fileKey", LinkOption.NOFOLLOW_LINKS);
    if (!files.getRootKey().equals(ids.get("fileKey"))) {
      throw WorkspaceFailure.changed();
    }
    files.verifyDirectory(null, files.getRootKey());
    return ids;
  }

  private static ProcessBuilder builder(WorkspaceFiles files, String command) throws IOException {
    Path root = files.getRoot();
    Map<String, Object> ids = identity(files);
    ProcessBuilder builder =
        new ProcessBuilder(
            PERL,
            "-MPOSIX",
            "-e",
            SESSION,
            "--",
            ids.get("dev").toString(),
            ids.get("ino").toString(),
            SANDBOX,
            "-D",
            "ROOT=" + root,
            "-D",
            "PRIVATE=" + privatePaths(root),
            "-p",
            POLICY,
            "/bin/sh",
            "-c",
            command);
    builder.directory(root.toFile());
    Map<String, String> environment = builder.environment();
    environment.clear();
    environment.put("PATH", "/usr/bin:/bin");
    environment.put("LANG", "en_US.UTF-8");
    environment.put("HOME", root.toString());
    return builder;
  }

  private static String privatePaths(Path root) {
    // macOS 沙箱正则不支持 (?i) 和非捕获组。按路径深度开始匹配，避免把项目上层的 .local 当作项目内容。
    String pattern =
        WorkspaceFiles.PRIVATE_NAME.pattern().replace("(?:", "(").replace(".*", "[^/]*");
    String insensitive =
        Pattern.compile("[a-z]")
            .matcher(pattern)
            .replaceAll(m -> "[" + m.group() + m.group().toUpperCase(Locale.ROOT) + "]");
    return "^"
        + "/[^/]+".repeat(root.getNameCount())
        + "/([^/]+/)*([.][^/]+|"
        + insensitive
        + ")(/|$)";
  }

  private Map<String, Object> run(String command, int timeout) throws IOException {
    ProcessBuilder builder = builder(files, command).redirectErrorStream(true);
    files.requireActive();
    Process process = builder.start();
    FutureTask<String> output = new FutureTask<>(() -> capture(process.getInputStream()));
    try {
      Thread.ofVirtual().name("workspace-command-output").start(output);
      process.getOutputStream().close();
      long started = System.nanoTime();
      while (!process.waitFor(Duration.ofMillis(50))) {
        files.requireActive();
        if (System.nanoTime() - started >= TimeUnit.SECONDS.toNanos(timeout)) {
          throw timeout();
        }
      }
      files.verifyDirectory(null, files.getRootKey());
      return result(process.exitValue(), output.get(2, TimeUnit.SECONDS));
    } catch (InterruptedException interrupted) {
      Thread.currentThread().interrupt();
      throw WorkspaceFailure.unknown();
    } catch (WorkspaceFailure failure) {
      if (WorkspaceFailure.UNKNOWN.equals(failure.getStatus())) {
        throw failure;
      }
      throw WorkspaceFailure.unknown();
    } catch (IOException | ExecutionException | TimeoutException | RuntimeException failure) {
      throw WorkspaceFailure.unknown();
    } finally {
      terminate(process);
      output.cancel(true);
    }
  }

  static Map<String, Object> result(int exit, String text) {
    Map<String, Object> result = new HashMap<>();
    result.put("exitCode", exit);
    result.put("output", text);
    if (exit != 0) {
      result.put(WorkspaceTools.STATUS, WorkspaceFailure.ERROR);
      result.put("code", "command_failed");
      result.put("message", "命令以非零状态退出，已有变更不会回滚。");
    }
    return result;
  }

  static WorkspaceFailure timeout() {
    return new WorkspaceFailure(
        WorkspaceFailure.UNKNOWN, "command_timeout", "命令超时，已请求终止进程组，可能已有部分变更。请先核实工作区，不要重试。");
  }

  static String capture(InputStream input) throws IOException {
    // 持续排空管道，不让大量输出阻塞子进程或占用无界内存。使用共享规则保留日志开头与末尾。
    try (input) {
      int window = BoundedToolOutput.MAX_READ_BYTES;
      byte[] preview = input.readNBytes(window * 2);
      byte[] chunk = new byte[window];
      long discarded = 0;
      int read;
      while ((read = input.read(chunk)) > 0) {
        // 第一个窗口固定，第二个窗口始终保留末尾，最终的码点安全裁剪交给共享实现。
        System.arraycopy(preview, window + read, preview, window, window - read);
        System.arraycopy(chunk, 0, preview, preview.length - read, read);
        discarded += read;
      }
      String text = BoundedToolOutput.commandOutput(new String(preview, StandardCharsets.UTF_8));
      return discarded == 0 ? text : text + "\n[中间另有 " + discarded + " 字节未采集]";
    }
  }

  private static void terminate(Process process) {
    // 即使前台 shell 已经返回，也回收仍持有输出管道的后台任务。仅向本次 setsid 创建的独立进程组发信号。
    boolean interrupted = Thread.interrupted();
    List<ProcessHandle> children = process.descendants().toList();
    try {
      ProcessBuilder kill = new ProcessBuilder("/bin/kill", "-KILL", "-" + process.pid());
      kill.environment().clear();
      kill.redirectOutput(ProcessBuilder.Redirect.DISCARD);
      kill.redirectError(ProcessBuilder.Redirect.DISCARD);
      Process cleanup = kill.start();
      if (!cleanup.waitFor(Duration.ofSeconds(1))) {
        cleanup.destroyForcibly();
      }
    } catch (InterruptedException cancelled) {
      interrupted = true;
    } catch (IOException unavailable) {
      // 同时保留 ProcessHandle 兜底，应对系统限制或进程组已经退出。
    } finally {
      children.stream().filter(ProcessHandle::isAlive).forEach(ProcessHandle::destroyForcibly);
      if (process.isAlive()) {
        process.destroyForcibly();
      }
      if (interrupted) {
        Thread.currentThread().interrupt();
      }
    }
  }
}
