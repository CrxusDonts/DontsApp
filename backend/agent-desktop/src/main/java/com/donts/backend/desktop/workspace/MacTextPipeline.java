package com.donts.backend.desktop.workspace;

import com.donts.backend.agent.infrastructure.engine.context.BoundedToolOutput;
import com.donts.backend.common.digest.DigestUtils;
import com.google.common.base.Utf8;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.SecureDirectoryStream;
import java.time.Duration;
import java.util.ArrayList;
import java.util.LinkedHashMap;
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

  /** 一个命令最多顺序执行六段，每次只运行一个进程。 */
  private static final int MAX_STAGES = 6;

  /** 行数简写一律还原为明确的选项与数量。 */
  private static final String LINES = "-n";

  /** grep 上下文选项可以紧接普通标志，行数可以紧接选项或作为独立参数。 */
  private static final Pattern CONTEXT = Pattern.compile("(-[EFcinvwx]*[ABC])([0-9]{0,4})");

  /** 只接受单词、整词引号、管道。显式排除拼接、替换、重定向与脚本。 */
  private static final Pattern TOKEN =
      Pattern.compile(
          "[ \\t]++|[|]|'[^'\\r\\n]*+'|\"[^\"$\\x60\\\\\\r\\n]*+\"|[\\p{L}\\p{M}\\p{N}_.,:/+@%=^-]++");

  /** 面向模型的实际支持范围。 */
  static final String DESCRIPTION =
      "经单次确认，用 Mac 系统工具处理一个项目 UTF-8 文件（≤1 MiB）或可见目录列表。"
          + "支持 cat、grep、wc、head、tail、sort、uniq、cut、cksum 和 ls，最多 6 段管道，每段中间结果限 1 MiB，非零退出时停止。"
          + "首段给相对路径，例 ls ./src/ | wc -l 或 grep -in -C 2 'todo' notes.txt | head -5。"
          + "grep 的 -A、-B、-C 各限 0 至 1000 行，搜索以 - 开头的文本时加 -e。"
          + "可用 tail -n +2 data.tsv | head -n20 跳过表头取 20 行。"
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
        if (input.startsWith("-")) {
          throw unsupported();
        }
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
      case "head", "tail" -> slice(name, args);
      case "cut" -> {
        if (!(args.size() == 2
            && List.of("-c", "-f").contains(args.getFirst())
            && args.getLast().matches("[1-9][0-9]{0,4}(-[1-9][0-9]{0,4})?"))) {
          throw unsupported();
        }
      }
      case "grep" -> grep(args);
      default -> throw unsupported();
    }
    result.addAll(args);
    return List.copyOf(result);
  }

  private static void slice(String name, List<String> args) throws WorkspaceFailure {
    if (args.isEmpty()) {
      return;
    }
    if (args.size() == 1) {
      String option = args.getFirst();
      if (!option.matches("-n?[1-9][0-9]{0,5}")) {
        throw unsupported();
      }
      args.set(0, option.substring(option.startsWith(LINES) ? 2 : 1));
      args.addFirst(LINES);
      return;
    }
    if (args.size() != 2 || !List.of(LINES, "-c").contains(args.getFirst())) {
      throw unsupported();
    }
    boolean fromLine = name.equals("tail") && LINES.equals(args.getFirst());
    if (!args.getLast().matches(fromLine ? "\\+?[1-9][0-9]{0,5}" : "[1-9][0-9]{0,5}")) {
      throw unsupported();
    }
  }

  private static void grep(List<String> args) throws WorkspaceFailure {
    String pattern = takeLast(args);
    if (!args.isEmpty() && List.of("--", "-e").contains(args.getLast())) {
      args.removeLast();
    } else if (pattern.startsWith("-")) {
      throw unsupported();
    }
    for (int i = 0; i < args.size(); i++) {
      String option = args.get(i);
      if (option.matches("-[EFcinvwx]+")) {
        continue;
      }
      Matcher context = CONTEXT.matcher(option);
      if (!context.matches()) {
        throw unsupported();
      }
      String count = context.group(2);
      if (count.isEmpty()) {
        if (i + 1 == args.size()) {
          throw unsupported();
        }
        count = args.remove(i + 1);
      }
      if (!count.matches("0|[1-9][0-9]{0,2}|1000")) {
        throw unsupported();
      }
      args.set(i, context.group(1) + count);
    }
    args.add("-e");
    args.add(pattern);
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
    return command;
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
    Map<String, Object> result =
        probe.run(files, "ready\n".getBytes(StandardCharsets.UTF_8), deadline(2));
    return Integer.valueOf(0).equals(result.get(EXIT_CODE))
        && "1:ready\n".equals(result.get(OUTPUT));
  }

  /**
   * @param text 已由工作区检查过的文本或可见目录投影，不直接把路径交给子进程
   * @param version 文件绑定父目录身份、文件身份、修改时间和内容；目录绑定自身身份与可见列表
   */
  private record Source(String text, String version) {
    @Override
    public String toString() {
      return "Source[redacted]";
    }
  }

  /** 审批期间只保留版本，不持有打开的目录、文件及用户正文。 */
  String version(WorkspaceFiles files) throws IOException {
    return read(files).version();
  }

  private Source read(WorkspaceFiles files) throws IOException {
    if (!listing) {
      try (SecureDirectoryStream<Path> parent = files.directory(source.getParent())) {
        WorkspaceFile file = files.read(parent, source);
        return new Source(file.content(), WorkspaceFiles.identity(parent) + "/" + file.version());
      }
    }
    try (SecureDirectoryStream<Path> directory = files.directory(source)) {
      Object identity = WorkspaceFiles.identity(directory);
      StringBuilder input = new StringBuilder();
      int remaining = WorkspaceFiles.MAX_BYTES;
      for (String entry : files.list(source)) {
        remaining -= Utf8.encodedLength(entry) + 1;
        if (remaining < 0) {
          throw new WorkspaceFailure(WorkspaceFailure.ERROR, "input_limit", "目录列表超过 1 MiB，请缩小范围。");
        }
        input.append(entry).append('\n');
      }
      files.verifyDirectory(source, identity);
      String text = input.toString();
      return new Source(text, identity + "/" + DigestUtils.sha256Hex(text));
    }
  }

  Map<String, Object> execute(WorkspaceFiles files, int seconds, String expected)
      throws IOException, InterruptedException {
    long deadline = deadline(seconds);
    Source current = read(files);
    if (!expected.equals(current.version())) {
      throw WorkspaceFailure.changed();
    }
    Map<String, Object> result =
        run(files, current.text().getBytes(StandardCharsets.UTF_8), deadline);
    files.verifyDirectory(null, files.getRootKey());
    return result;
  }

  /**
   * @param exit 当前段的真实退出码
   * @param output 仅当后续仍有命令时保留中间字节，最多额外读取一个字节判定超限
   * @param text 末段输出预览，不能作为后续输入
   * @param errors 单独排空的有界诊断，不能参与文本处理
   */
  private record Stage(int exit, byte[] output, String text, String errors) {
    @Override
    public String toString() {
      return "Stage[exit=" + exit + "]";
    }
  }

  private static long deadline(int seconds) {
    return System.nanoTime() + TimeUnit.SECONDS.toNanos(seconds);
  }

  private Map<String, Object> run(WorkspaceFiles files, byte[] input, long deadline)
      throws InterruptedException {
    Map<String, Object> result = new LinkedHashMap<>();
    StringBuilder diagnostics = new StringBuilder();
    for (int index = 0; index < stages.size(); index++) {
      int number = index + 1;
      List<String> argv = stages.get(index);
      boolean last = number == stages.size();
      Stage stage;
      try {
        stage = executeStage(files, argv, input, last, deadline);
      } catch (TimeoutException timeout) {
        return failure(result, number, "command_timeout", "超出整条命令的时间限制，已停止。");
      } catch (ExecutionException | IOException failure) {
        return failure(result, number, "command_io", "未能完成本机文本处理。");
      }
      if (!stage.errors().isEmpty()) {
        diagnostics.append("第 ").append(number).append(" 段：").append(stage.errors()).append('\n');
        result.put("stderr", BoundedToolOutput.commandOutput(diagnostics.toString()));
      }
      if (!last && stage.output().length > WorkspaceFiles.MAX_BYTES) {
        result.put(EXIT_CODE, stage.exit());
        return failure(result, number, "command_output_limit", "中间输出超过 1 MiB，已停止。请先缩小输入范围。");
      }
      if (last || stage.exit() != 0) {
        result.put(EXIT_CODE, stage.exit());
        String text =
            last
                ? stage.text()
                : BoundedToolOutput.commandOutput(
                    new String(stage.output(), StandardCharsets.UTF_8));
        result.put(OUTPUT, text);
        if (stage.exit() != 0) {
          String why =
              stage.exit() == 1 && argv.getFirst().equals("/usr/bin/grep") ? "，grep 未匹配" : "";
          return failure(result, number, "command_failed", "退出码 " + stage.exit() + why + "。");
        }
        return result;
      }
      input = stage.output();
    }
    throw new IllegalStateException("缺少命令。");
  }

  private static Map<String, Object> failure(
      Map<String, Object> result, int number, String code, String message) {
    result.put(WorkspaceTools.STATUS, WorkspaceFailure.ERROR);
    result.put("failedStage", number);
    result.put("code", code);
    result.put("message", "第 " + number + " 段" + message + "后续命令未执行。");
    return result;
  }

  /** 全部子进程和输入、输出、诊断管道共用剩余时间，不能按段重置。 */
  private static long remaining(long deadline) throws TimeoutException {
    long nanos = deadline - System.nanoTime();
    if (nanos <= 0) {
      throw new TimeoutException();
    }
    return nanos;
  }

  private static Stage executeStage(
      WorkspaceFiles files, List<String> argv, byte[] input, boolean last, long deadline)
      throws IOException, InterruptedException, ExecutionException, TimeoutException {
    files.requireActive();
    remaining(deadline);
    Process process = builder(argv).start();
    FutureTask<String> errors =
        new FutureTask<>(() -> MacWorkspaceCommand.capture(process.getErrorStream()));
    FutureTask<byte[]> output =
        new FutureTask<>(
            () -> {
              try (InputStream stream = process.getInputStream()) {
                byte[] data = stream.readNBytes(WorkspaceFiles.MAX_BYTES + 1);
                if (data.length > WorkspaceFiles.MAX_BYTES && process.isAlive()) {
                  process.destroyForcibly();
                }
                return data;
              }
            });
    FutureTask<String> preview =
        new FutureTask<>(() -> MacWorkspaceCommand.capture(process.getInputStream()));
    FutureTask<Void> writer =
        new FutureTask<>(
            () -> {
              try (OutputStream pipe = process.getOutputStream()) {
                pipe.write(input);
              }
              return null;
            });
    try {
      Thread.ofVirtual().name("workspace-error").start(errors);
      Thread.ofVirtual().name("workspace-output").start(last ? preview : output);
      Thread.ofVirtual().name("workspace-input").start(writer);
      while (!process.waitFor(
          Math.min(remaining(deadline), TimeUnit.MILLISECONDS.toNanos(40)), TimeUnit.NANOSECONDS)) {
        files.requireActive();
      }
      files.requireActive();
      int exit = process.exitValue();
      byte[] bytes = last ? null : output.get(remaining(deadline), TimeUnit.NANOSECONDS);
      if (!last && bytes.length > WorkspaceFiles.MAX_BYTES) {
        return new Stage(exit, bytes, null, "");
      }
      String text = last ? preview.get(remaining(deadline), TimeUnit.NANOSECONDS) : null;
      String diagnostic = errors.get(remaining(deadline), TimeUnit.NANOSECONDS);
      try {
        writer.get(remaining(deadline), TimeUnit.NANOSECONDS);
      } catch (ExecutionException stopped) {
        // head 达到行数或字节数后可正常提前关闭输入；失败段仍需保留程序自身的诊断。
        if (!(stopped.getCause() instanceof IOException)
            || (exit == 0 && !argv.getFirst().equals("/usr/bin/head"))) {
          throw stopped;
        }
      }
      return new Stage(exit, bytes, text, diagnostic);
    } finally {
      if (process.isAlive()) {
        process.destroyForcibly();
      }
      writer.cancel(true);
      output.cancel(true);
      preview.cancel(true);
      errors.cancel(true);
      if (process.isAlive()) {
        process.waitFor(Duration.ofSeconds(1));
      }
    }
  }
}
