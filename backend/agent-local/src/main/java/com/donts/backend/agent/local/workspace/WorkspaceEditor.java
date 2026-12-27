package com.donts.backend.agent.local.workspace;

import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.google.common.base.Utf8;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.channels.SeekableByteChannel;
import java.nio.charset.StandardCharsets;
import java.nio.file.FileAlreadyExistsException;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.NoSuchFileException;
import java.nio.file.Path;
import java.nio.file.SecureDirectoryStream;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.PosixFileAttributeView;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import lombok.RequiredArgsConstructor;

/** 单次审批只对应新建一个文件或对一个唯一片段进行精确替换。 */
@RequiredArgsConstructor
final class WorkspaceEditor {
  /** 工作区相对路径字段。 */
  private static final String PATH = "path";

  /** 单次完整变更预览上限，按 UTF-8 字节计，超过时要求拆分变更。 */
  static final int MAX_CHANGE = 64 * 1024;

  /** 工作区授权和只读版本记录。 */
  private final WorkspaceFiles files;

  /** 单次审批、取消与回执。 */
  private final WorkspaceEffects effects;

  Map<String, Object> write(String id, Map<String, Object> args)
      throws IOException, InterruptedException {
    Path path = WorkspaceFiles.relative(args.get(PATH), false);
    String content = text(args, "content");
    Object directoryKey;
    try (SecureDirectoryStream<Path> parent = files.directory(path.getParent())) {
      directoryKey = WorkspaceFiles.identity(parent);
      requireAbsent(parent, path.getFileName());
    }
    Change change = new Change(path, directoryKey, null, content);
    String preview = "新建 UTF-8 文件，不覆盖已有文件。完整内容如下\n" + content;
    return propose(id, AgentToolNames.WRITE_FILE, change, preview);
  }

  Map<String, Object> edit(String id, Map<String, Object> args)
      throws IOException, InterruptedException {
    Path path = WorkspaceFiles.relative(args.get(PATH), false);
    String before = text(args, "old_string");
    String after = text(args, "new_string");
    if (before.isEmpty() || before.equals(after)) {
      throw new IllegalArgumentException("替换片段不能为空或与原文相同。");
    }

    // 预览只建立在当前授权和最近读取的版本上，不将目录句柄保留到审批结束。
    WorkspaceFile original;
    Object directoryKey;
    try (SecureDirectoryStream<Path> parent = files.directory(path.getParent())) {
      directoryKey = WorkspaceFiles.identity(parent);
      original = files.read(parent, path);
      effects.verifyEdit(id, path, directoryKey, original);
    }
    String source = original.content();
    int start = source.indexOf(before);
    if (start < 0 || source.indexOf(before, start + 1) >= 0) {
      throw new WorkspaceFailure(
          WorkspaceFailure.ERROR, "match_not_unique", "原文必须精确匹配一次，请重新读取后提供唯一片段。");
    }
    String replacement =
        source.substring(0, start) + after + source.substring(start + before.length());
    if (Utf8.encodedLength(replacement) > WorkspaceFiles.MAX_BYTES) {
      throw WorkspaceFailure.invalidText();
    }
    int line = 1 + (int) source.substring(0, start).chars().filter(c -> c == '\n').count();
    String preview =
        "从第 "
            + line
            + " 行开始精确替换一次\n- "
            + before.replace("\n", "\n- ")
            + "\n+ "
            + after.replace("\n", "\n+ ");
    Change change = new Change(path, directoryKey, original, replacement);
    return propose(id, AgentToolNames.EDIT_FILE, change, preview);
  }

  private static String text(Map<String, Object> args, String field) throws WorkspaceFailure {
    if (!(args.get(field) instanceof String value) || value.indexOf('\0') >= 0) {
      throw WorkspaceFailure.invalidText();
    }
    if (Utf8.encodedLength(value) > MAX_CHANGE) {
      throw tooLarge();
    }
    return value;
  }

  private static WorkspaceFailure tooLarge() {
    return new WorkspaceFailure(
        WorkspaceFailure.ERROR, "change_too_large", "审批预览不能超过 64 KiB，请拆分为更小的修改。");
  }

  private static void requireAbsent(SecureDirectoryStream<Path> parent, Path name)
      throws IOException {
    try {
      WorkspaceFiles.attributes(parent, name);
    } catch (NoSuchFileException absent) {
      return;
    }
    throw exists();
  }

  private static WorkspaceFailure exists() {
    return new WorkspaceFailure(
        WorkspaceFailure.ERROR, "already_exists", "目标已存在，新建不能覆盖。读文件后可用 edit_file。");
  }

  private Map<String, Object> propose(String id, String tool, Change change, String preview)
      throws IOException, InterruptedException {
    String displayed = visiblePreview(preview);
    if (Utf8.encodedLength(displayed) > MAX_CHANGE) {
      throw tooLarge();
    }
    String version =
        change.directoryKey()
            + "/"
            + (change.original() == null ? "new" : change.original().version());
    WorkspaceRequest request =
        effects.request(id, tool, change.path().toString(), displayed, version);
    return effects.run(request, () -> commit(change));
  }

  // 只转义审批卡片，不改变写入内容。显式标注转义模式，并区分原文中的反斜杠和实际控制符。
  private static String visiblePreview(String preview) {
    if (preview.codePoints().noneMatch(WorkspaceEditor::needsEscape)) {
      return preview;
    }
    StringBuilder out = new StringBuilder("预览中控制字符显示为 \\u{码点}，反斜杠显示为 \\\\。写入时保留原文。\n");
    for (int i = 0; i < preview.length(); ) {
      int c = preview.codePointAt(i);
      if (needsEscape(c)) {
        out.append("\\u{").append(Integer.toHexString(c).toUpperCase(Locale.ROOT)).append('}');
      } else if (c == '\\') {
        out.append("\\\\");
      } else {
        out.appendCodePoint(c);
      }
      i += Character.charCount(c);
    }
    return out.toString();
  }

  private static boolean needsEscape(int c) {
    return switch (Character.getType(c)) {
      case Character.CONTROL -> c != '\n';
      case Character.FORMAT, Character.LINE_SEPARATOR, Character.PARAGRAPH_SEPARATOR -> true;
      default -> false;
    };
  }

  private Map<String, Object> commit(Change change) throws IOException {
    Path path = change.path();
    Path name = path.getFileName();
    Path pending = Path.of(".donts-stage-" + UUID.randomUUID());
    boolean published = false;
    try (SecureDirectoryStream<Path> parent = files.directory(path.getParent())) {
      if (!change.directoryKey().equals(WorkspaceFiles.identity(parent))) {
        throw WorkspaceFailure.changed();
      }
      // 先以仅本人可读写的权限在同一目录完整写入临时文件。清理时只移除本次创建的文件。
      Object pendingKey = null;
      try {
        try (SeekableByteChannel channel =
            parent.newByteChannel(
                pending,
                Set.of(
                    StandardOpenOption.CREATE_NEW,
                    StandardOpenOption.WRITE,
                    LinkOption.NOFOLLOW_LINKS),
                PosixFilePermissions.asFileAttribute(
                    PosixFilePermissions.fromString("rw-------")))) {
          pendingKey = WorkspaceFiles.attributes(parent, pending).fileKey();
          ByteBuffer bytes = StandardCharsets.UTF_8.encode(change.content());
          while (bytes.hasRemaining()) {
            files.requireActive();
            channel.write(bytes);
          }
          if (channel instanceof FileChannel file) {
            file.force(true);
          }
        }
        verifyDestination(change, parent, pending);
        if (!pendingKey.equals(WorkspaceFiles.attributes(parent, pending).fileKey())) {
          throw WorkspaceFailure.changed();
        }
        files.requireActive();
        // 新建通过硬链接原子发布，内核拒绝覆盖任意同名项。编辑用同一目录句柄原子改名。
        if (change.original() == null) {
          Path target = files.getRoot().resolve(path);
          Files.createLink(target, target.resolveSibling(pending));
          published = true;
          parent.deleteFile(pending);
        } else {
          parent.move(pending, parent, name);
          published = true;
        }
        Object expectedKey = pendingKey;
        pendingKey = null;
        WorkspaceFile saved = files.read(parent, path);
        if (!saved.key().equals(expectedKey) || !saved.content().equals(change.content())) {
          throw WorkspaceFailure.unknown();
        }
        files.remember(path, saved);
        return Map.of(
            PATH,
            path.toString(),
            "sha256",
            saved.digest(),
            "bytes",
            Utf8.encodedLength(saved.content()));
      } finally {
        if (pendingKey != null
            && pendingKey.equals(WorkspaceFiles.attributes(parent, pending).fileKey())) {
          parent.deleteFile(pending);
        }
      }
    } catch (IOException | RuntimeException failure) {
      if (published) {
        throw WorkspaceFailure.unknown();
      }
      if (failure instanceof FileAlreadyExistsException) {
        throw exists();
      }
      throw failure;
    }
  }

  private void verifyDestination(Change change, SecureDirectoryStream<Path> parent, Path pending)
      throws IOException {
    Path path = change.path();
    Path name = path.getFileName();
    if (change.original() == null) {
      files.verifyDirectory(path.getParent(), change.directoryKey());
      requireAbsent(parent, name);
    } else {
      if (!change.original().equals(files.read(parent, path))) {
        throw WorkspaceFailure.changed();
      }
      PosixFileAttributeView source =
          parent.getFileAttributeView(
              name, PosixFileAttributeView.class, LinkOption.NOFOLLOW_LINKS);
      PosixFileAttributeView staged =
          parent.getFileAttributeView(
              pending, PosixFileAttributeView.class, LinkOption.NOFOLLOW_LINKS);
      staged.setPermissions(source.readAttributes().permissions());
    }
  }

  /**
   * 单一文件变更在审批期间冻结的状态。
   *
   * @param path 工作区内的相对路径
   * @param directoryKey 父目录的真实文件系统标识
   * @param original 原文件版本，新建时为空
   * @param content 预期完整内容
   */
  private record Change(Path path, Object directoryKey, WorkspaceFile original, String content) {
    @Override
    public String toString() {
      return "Change[create=" + (original == null) + "]";
    }
  }
}
