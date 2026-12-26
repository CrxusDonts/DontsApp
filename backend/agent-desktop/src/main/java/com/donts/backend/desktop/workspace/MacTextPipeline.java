package com.donts.backend.desktop.workspace;

import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.SecureDirectoryStream;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * 已签名应用内的命令。程序只能从标准输入读取，路径只交给工作区适配器。
 * 不把未受限的脚本交给继承了应用网络、私有目录及其它授权的子进程。
 *
 * @param source 唯一的相对路径
 * @param listing 目录可见条目作为输入
 * @param stages 均为固定绝对路径和已解析的受限选项，不含文件名
 */
record MacTextPipeline(Path source, boolean listing, List<List<String>> stages) {
  /** macOS 的 cat 位于系统 /bin 下。 */
  private static final String CAT = "/bin/cat";

  /** 与独立宿主的命令回执保持一致。 */
  private static final String EXIT_CODE = "exitCode";

  /** 只回传有界的标准输出和诊断。 */
  private static final String OUTPUT = "output";

  /** 同时启动的进程上限。 */
  private static final int MAX_STAGES = 6;

  /** 只接受单词、整词引号、管道。显式排除拼接、替换、重定向与脚本。 */
  private static final Pattern TOKEN =
      Pattern.compile(
          "[ \\t]++|[|]|'[^'\\r\\n]*+'|\"[^\"$\\x60\\\\\\r\\n]*+\"|[\\p{L}\\p{M}\\p{N}_.,:/+@%=^-]++");

  /** 面向模型的实际支持范围。 */
  static final String DESCRIPTION =
      "经单次确认，用 Mac 系统工具处理一个项目 UTF-8 文件（≤1 MiB）或可见目录列表。"
          + "支持 cat、grep、wc、head、tail、sort、uniq、cut、cksum 和 ls，最多 6 段管道。"
          + "首段给相对路径，例 grep -in 'todo' notes.txt | head -n 5 或 ls src | wc -l。"
          + "不支持 shell、脚本、展开、重定向和写入。写文件另用 edit_file 或 write_file。";

  static MacTextPipeline parse(String command) throws WorkspaceFailure {
    List<List<String>> words = tokenize(command);
    boolean listing = "ls".equals(words.getFirst().getFirst());
    List<List<String>> stages = new ArrayList<>();
    Path source = null;
    for (List<String> stage : words) {
      String program = stage.removeFirst();
      if (stages.isEmpty()) {
        String input =
            listing && (stage.isEmpty() || stage.equals(List.of("-1"))) ? "." : takeLast(stage);
        source = WorkspaceFiles.relative(input, listing);
      }
      stages.add(arguments(program, stage, listing && stages.isEmpty()));
    }
    return new MacTextPipeline(source, listing, List.copyOf(stages));
  }

  private static List<List<String>> tokenize(String command) throws WorkspaceFailure {
    Matcher tokens = TOKEN.matcher(command);
    List<List<String>> stages = new ArrayList<>();
    stages.add(new ArrayList<>());
    int at = 0;
    boolean separator = true;
    while (tokens.find()) {
      if (tokens.start() != at) {
        throw unsupported();
      }
      at = tokens.end();
      String token = tokens.group();
      if (token.isBlank()) {
        separator = true;
      } else if (token.equals("|")) {
        if (stages.getLast().isEmpty() || stages.size() >= MAX_STAGES) {
          throw unsupported();
        }
        stages.add(new ArrayList<>());
        separator = true;
      } else {
        if (!separator || stages.getLast().size() >= 12) {
          throw unsupported();
        }
        boolean quoted = token.startsWith("'") || token.startsWith("\"");
        stages.getLast().add(quoted ? token.substring(1, token.length() - 1) : token);
        separator = false;
      }
    }
    if (at != command.length() || stages.getLast().isEmpty()) {
      throw unsupported();
    }
    return stages;
  }

  private static String takeLast(List<String> words) throws WorkspaceFailure {
    if (words.isEmpty()) {
      throw unsupported();
    }
    return words.removeLast();
  }

  private static List<String> arguments(String name, List<String> args, boolean listing)
      throws WorkspaceFailure {
    if (listing && (args.isEmpty() || args.equals(List.of("-1")))) {
      // 应用只能看到过滤后的目录，绝不让系统 ls 直接枚举真实目录。
      return List.of(CAT);
    }
    List<String> result = new ArrayList<>();
    result.add(name.equals("cat") ? CAT : "/usr/bin/" + name);
    switch (name) {
      case "cat" -> flags(args, "-[bnsv]+");
      case "wc" -> flags(args, "-[clmw]+");
      case "sort" -> flags(args, "-[bdfinru]+");
      case "uniq" -> flags(args, "-[cdui]+");
      case "cksum" -> flags(args, "");
      case "head", "tail" -> {
        if (!args.isEmpty()
            && !(args.size() == 2
                && List.of("-n", "-c").contains(args.getFirst())
                && args.getLast().matches("[1-9][0-9]{0,5}"))) {
          throw unsupported();
        }
      }
      case "cut" -> {
        if (!(args.size() == 2
            && List.of("-c", "-f").contains(args.getFirst())
            && args.getLast().matches("[1-9][0-9]{0,4}(-[1-9][0-9]{0,4})?"))) {
          throw unsupported();
        }
      }
      case "grep" -> {
        String pattern = takeLast(args);
        flags(args, "-[EFcinvwx]+");
        args.add("-e");
        args.add(pattern);
      }
      default -> throw unsupported();
    }
    result.addAll(args);
    return List.copyOf(result);
  }

  private static void flags(List<String> args, String allowed) throws WorkspaceFailure {
    for (String arg : args) {
      if (allowed.isEmpty() || !arg.matches(allowed)) {
        throw unsupported();
      }
    }
  }

  private static WorkspaceFailure unsupported() {
    return new WorkspaceFailure("denied", "unsupported_command", DESCRIPTION);
  }

  private static ProcessBuilder builder(List<String> argv) {
    ProcessBuilder command = new ProcessBuilder(argv).directory(Path.of("/").toFile());
    command.environment().clear();
    command.environment().put("LANG", "en_US.UTF-8");
    return command.redirectErrorStream(true);
  }

  static boolean available(WorkspaceFiles files) throws IOException, InterruptedException {
    files.verifyDirectory(null, files.getRootKey());
    for (String binary :
        List.of(
            CAT,
            "/usr/bin/grep",
            "/usr/bin/head",
            "/usr/bin/tail",
            "/usr/bin/sort",
            "/usr/bin/wc",
            "/usr/bin/uniq",
            "/usr/bin/cut",
            "/usr/bin/cksum")) {
      if (!Files.isExecutable(Path.of(binary))) {
        return false;
      }
    }
    MacTextPipeline probe = parse("cat sample | grep -n ready");
    Map<String, Object> result = probe.run(files, "ready\n".getBytes(StandardCharsets.UTF_8), 2);
    return result.get(EXIT_CODE).equals(0) && result.get(OUTPUT).equals("1:ready\n");
  }

  Map<String, Object> execute(WorkspaceFiles files, int seconds)
      throws IOException, InterruptedException {
    String input;
    if (listing) {
      List<String> entries = files.list(source);
      input = entries.isEmpty() ? "" : String.join("\n", entries) + "\n";
    } else {
      try (SecureDirectoryStream<Path> parent = files.directory(source.getParent())) {
        input = files.read(parent, source).content();
      }
    }
    Map<String, Object> result = run(files, input.getBytes(StandardCharsets.UTF_8), seconds);
    files.verifyDirectory(null, files.getRootKey());
    return result;
  }

  private Map<String, Object> run(WorkspaceFiles files, byte[] input, int seconds)
      throws IOException, InterruptedException {
    files.requireActive();
    long start = System.nanoTime();
    List<ProcessBuilder> commands = stages.stream().map(MacTextPipeline::builder).toList();
    List<Process> processes = ProcessBuilder.startPipeline(commands);
    FutureTask<String> output =
        new FutureTask<>(() -> MacWorkspaceCommand.capture(processes.getLast().getInputStream()));
    FutureTask<Void> writer =
        new FutureTask<>(
            () -> {
              try (OutputStream pipe = processes.getFirst().getOutputStream()) {
                pipe.write(input);
              }
              return null;
            });
    try {
      Thread.ofVirtual().name("workspace-input").start(writer);
      Thread.ofVirtual().name("workspace-output").start(output);
      int exit = 0;
      for (Process process : processes) {
        while (!process.waitFor(Duration.ofMillis(40))) {
          files.requireActive();
          if (System.nanoTime() - start > TimeUnit.SECONDS.toNanos(seconds)) {
            throw new WorkspaceFailure(WorkspaceFailure.ERROR, "command_timeout", "本机文本命令超时，已停止。");
          }
        }
        // 下游 head 读够行数后会主动关闭管道，允许上游因 SIGPIPE 正常结束。
        if (process.exitValue() != 0
            && !(process != processes.getLast() && process.exitValue() == 141)) {
          exit = process.exitValue();
        }
      }
      try {
        writer.get(1, TimeUnit.SECONDS);
      } catch (ExecutionException stopped) {
        if (!(stopped.getCause() instanceof IOException)
            || !commands.getFirst().command().getFirst().equals("/usr/bin/head")
                && processes.stream().noneMatch(p -> p.exitValue() == 141)
                && exit == 0) {
          throw stopped;
        }
      }
      String text = output.get(1, TimeUnit.SECONDS);
      return exit == 0
          ? Map.of(EXIT_CODE, exit, OUTPUT, text)
          : Map.of(
              EXIT_CODE,
              exit,
              OUTPUT,
              text,
              WorkspaceTools.STATUS,
              WorkspaceFailure.ERROR,
              "code",
              "command_failed",
              "message",
              "命令以非零状态退出，grep 退出 1 表示未匹配。");
    } catch (TimeoutException | ExecutionException problem) {
      throw new IOException("文本管道未完成。", problem);
    } finally {
      for (Process process : processes) {
        if (process.isAlive()) {
          process.destroyForcibly();
        }
      }
      writer.cancel(true);
      output.cancel(true);
    }
  }
}
