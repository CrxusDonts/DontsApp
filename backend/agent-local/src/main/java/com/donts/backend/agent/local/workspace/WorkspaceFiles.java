package com.donts.backend.agent.local.workspace;

import com.donts.backend.agent.infrastructure.engine.context.BoundedToolOutput;
import com.donts.backend.common.validation.RelativePath;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.SeekableByteChannel;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.StandardCharsets;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.NoSuchFileException;
import java.nio.file.Path;
import java.nio.file.SecureDirectoryStream;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.BasicFileAttributeView;
import java.nio.file.attribute.BasicFileAttributes;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.CancellationException;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.BooleanSupplier;
import java.util.regex.Pattern;
import lombok.Getter;

/** 以用户确认的根目录身份为锚点，逐级从目录描述符打开子目录，拒绝链接和特殊文件。 */
final class WorkspaceFiles {
  /** 单文件完整读取与精确替换的共同上限。 */
  static final int MAX_BYTES = 1024 * 1024;

  /** 限制单次遍历成本，防止意外进入巨大生成目录。 */
  private static final int MAX_ENTRIES = 10_000;

  /** 无需进一步解释即可识别的凭据文件、密钥及敏感目录。 */
  static final Pattern PRIVATE_NAME = privateNamePattern();

  private static Pattern privateNamePattern() {
    // 同一份敏感名称规则也会编入 Mac 的签名服务，服务不接受调用方提供的权限配置。
    try {
      String rule =
          org.apache.commons.io.IOUtils.resourceToString(
                  "/local/private-name.regex", StandardCharsets.UTF_8)
              .strip();
      if (rule.isEmpty()) {
        throw new IllegalStateException("缺少本机隐私规则。");
      }
      return Pattern.compile(rule);
    } catch (IOException missing) {
      throw new IllegalStateException("无法加载本机隐私规则。", missing);
    }
  }

  /** 禁止把凭据目录内的普通子目录重新选作工作区。 */
  private static final Set<String> PRIVATE_DIRS =
      Set.of(".ssh", ".aws", ".gnupg", ".azure", ".kube", ".docker", ".git", ".codex", ".config");

  /** 本轮最近一次读取或写入的版本，避免审批已过期的模型修改。 */
  private final Map<Path, String> versions = new ConcurrentHashMap<>();

  /** 授权时解析的真实根目录，仅在本机用于校验身份和配置进程。 */
  @Getter private final Path root;

  /** 即使同名目录被替换，也不能沿用原目录的授权。 */
  @Getter private final Object rootKey;

  /** 检查当前对话、账号和任务代次仍具有效授权。 */
  private final BooleanSupplier active;

  WorkspaceFiles(Path selected, BooleanSupplier active) {
    this.active = Objects.requireNonNull(active);
    try {
      BasicFileAttributes attributes =
          Files.readAttributes(selected, BasicFileAttributes.class, LinkOption.NOFOLLOW_LINKS);
      root = validateRoot(selected, null);
      rootKey = attributes.fileKey();
      if (rootKey == null || !attributes.isDirectory()) {
        throw WorkspaceFailure.denied();
      }
    } catch (IOException failure) {
      throw new IllegalArgumentException("需要有效的工作区目录。");
    }
  }

  static Path validateRoot(Path selected, Path dataDir) throws IOException {
    Path root = selected.toRealPath();
    Path home = Path.of(System.getProperty("user.home")).toRealPath();
    if (!Files.isDirectory(selected, LinkOption.NOFOLLOW_LINKS)
        || root.getNameCount() < 2
        || (root.startsWith("/Users") && root.getNameCount() == 2)
        || home.startsWith(root)
        || !visible(root.getFileName().toString())
        || root.startsWith(home.resolve("Library"))
        || root.startsWith("/System")
        || root.startsWith("/private/etc")
        || root.startsWith("/private/var/root")) {
      throw WorkspaceFailure.denied();
    }
    for (Path part : root) {
      if (PRIVATE_DIRS.contains(part.toString().toLowerCase(Locale.ROOT))) {
        throw WorkspaceFailure.denied();
      }
    }
    // 不让项目根包含会话、模型配置和密钥，也不能直接把内部子目录用作工作区。
    if (dataDir != null) {
      Path data = dataDir.toRealPath();
      if (root.startsWith(data) || data.startsWith(root)) {
        throw WorkspaceFailure.denied();
      }
    }
    return root;
  }

  void verifyReadVersion(Path path, WorkspaceFile file) throws WorkspaceFailure {
    String previous = versions.get(path);
    if (previous == null) {
      throw new WorkspaceFailure(
          WorkspaceFailure.ERROR, "read_required", "请先在本轮通过 read_file 读取目标文件，再提交精确替换。");
    }
    if (!previous.equals(file.version())) {
      throw WorkspaceFailure.changed();
    }
  }

  void remember(Path path, WorkspaceFile file) {
    versions.put(path, file.version());
  }

  void requireActive() {
    if (Thread.currentThread().isInterrupted() || !active.getAsBoolean()) {
      throw new CancellationException("本次工作区授权已失效。");
    }
  }

  static Path relative(Object value, boolean directory) throws WorkspaceFailure {
    if (!(value instanceof String raw) || raw.length() > 4096 || raw.startsWith("/")) {
      throw WorkspaceFailure.denied();
    }
    if (directory && (raw.equals(".") || raw.equals("./"))) {
      return Path.of(".");
    }
    try {
      // 只兼容一次 ./ 和目录列表返回的尾斜杠。保留其余空段及点段，交给逐段校验拒绝。
      String input = raw.startsWith("./") ? raw.substring(2) : raw;
      if (directory && input.endsWith("/")) {
        input = input.substring(0, input.length() - 1);
      }
      // 沿用共享路径段约束，同时容纳 Java 工程等较深的源文件树。
      String[] parts = input.split("/", -1);
      if (parts.length > 64) {
        throw WorkspaceFailure.denied();
      }
      for (int index = 0; index < parts.length; index++) {
        parts[index] = RelativePath.normalize(parts[index]);
        if (!visible(parts[index])) {
          throw WorkspaceFailure.denied();
        }
      }
      return Path.of(String.join("/", parts));
    } catch (IllegalArgumentException invalid) {
      throw WorkspaceFailure.denied();
    }
  }

  private static boolean visible(String name) {
    return !name.startsWith(".")
        && name.equals(name.strip())
        && name.codePoints().noneMatch(c -> Character.getType(c) == Character.FORMAT)
        && !PRIVATE_NAME.matcher(name.toLowerCase(Locale.ROOT)).matches();
  }

  SecureDirectoryStream<Path> directory(Path relative) throws IOException {
    requireActive();
    DirectoryStream<Path> opened = Files.newDirectoryStream(root);
    if (!(opened instanceof SecureDirectoryStream<Path> current)) {
      opened.close();
      throw WorkspaceFailure.denied();
    }
    // 根目录重新打开后必须校验实际描述符的身份，不信任已检查过的绝对路径。
    try {
      if (!rootKey.equals(identity(current))) {
        throw WorkspaceFailure.changed();
      }
      if (relative != null && !relative.toString().equals(".")) {
        for (Path part : relative) {
          if (!attributes(current, part).isDirectory()) {
            throw WorkspaceFailure.denied();
          }
          SecureDirectoryStream<Path> previous = current;
          current = previous.newDirectoryStream(part, LinkOption.NOFOLLOW_LINKS);
          previous.close();
        }
      }
      return current;
    } catch (IOException | RuntimeException failure) {
      current.close();
      throw failure;
    }
  }

  static Object identity(SecureDirectoryStream<Path> directory) throws IOException {
    Object key =
        directory.getFileAttributeView(BasicFileAttributeView.class).readAttributes().fileKey();
    if (key == null) {
      throw WorkspaceFailure.denied();
    }
    return key;
  }

  static BasicFileAttributes attributes(SecureDirectoryStream<Path> parent, Path name)
      throws IOException {
    return parent
        .getFileAttributeView(name, BasicFileAttributeView.class, LinkOption.NOFOLLOW_LINKS)
        .readAttributes();
  }

  void verifyDirectory(Path relative, Object expected) throws IOException {
    try (SecureDirectoryStream<Path> opened = directory(relative)) {
      if (!expected.equals(identity(opened))) {
        throw WorkspaceFailure.changed();
      }
    }
  }

  List<String> list(Path path) throws IOException {
    WorkspaceListing listing = listing(path, MAX_ENTRIES);
    if (listing.limited()) {
      throw new WorkspaceFailure("error", "too_many_entries", "目录超过一万项，请指定更具体的路径。");
    }
    return listing.entries();
  }

  WorkspaceListing listing(Path path, int limit) throws IOException {
    try (SecureDirectoryStream<Path> dir = directory(path)) {
      List<String> entries = new ArrayList<>();
      int visited = 0;
      boolean limited = false;
      for (Path child : dir) {
        requireActive();
        if (visited == limit) {
          limited = true;
          break;
        }
        visited++;
        Path name = child.getFileName();
        // 仅列出后续可访问的条目。并发删改不应泄露隐藏条目，也不必让整页失败。
        try {
          relative(name.toString(), false);
          BasicFileAttributes entry = attributes(dir, name);
          if (entry.isDirectory()) {
            entries.add(name + "/");
          } else if (entry.isRegularFile() && singleLink(path.resolve(name))) {
            entries.add(name.toString());
          }
        } catch (WorkspaceFailure | NoSuchFileException skipped) {
          // 隐藏、越权或已经消失。
        }
      }
      verifyDirectory(path, identity(dir));
      entries.sort(String::compareTo);
      return new WorkspaceListing(entries, visited, limited);
    }
  }

  private boolean singleLink(Path path) throws IOException {
    // BasicFileAttributeView 不包含链接数。此处仅查询元数据，实际内容始终经目录描述符读取。
    return Integer.valueOf(1)
        .equals(Files.getAttribute(root.resolve(path), "unix:nlink", LinkOption.NOFOLLOW_LINKS));
  }

  WorkspaceFile read(SecureDirectoryStream<Path> parent, Path path) throws IOException {
    return read(parent, path, MAX_BYTES);
  }

  WorkspaceFile read(SecureDirectoryStream<Path> parent, Path path, int limit) throws IOException {
    Path name = path.getFileName();
    BasicFileAttributes before = attributes(parent, name);
    if (!before.isRegularFile() || before.fileKey() == null || !singleLink(path)) {
      throw WorkspaceFailure.denied();
    }
    if (before.size() > Math.min(MAX_BYTES, limit)) {
      throw WorkspaceFailure.invalidText();
    }
    // 额外读取一字节即可发现读取期间增长的文件，避免无界分配。
    ByteBuffer bytes = ByteBuffer.allocate((int) before.size() + 1);
    try (SeekableByteChannel file =
        parent.newByteChannel(name, Set.of(StandardOpenOption.READ, LinkOption.NOFOLLOW_LINKS))) {
      while (bytes.hasRemaining() && file.read(bytes) != -1) {
        requireActive();
      }
    }
    BasicFileAttributes after = attributes(parent, name);
    if (!before.fileKey().equals(after.fileKey())
        || !before.lastModifiedTime().equals(after.lastModifiedTime())
        || before.size() != bytes.position()
        || before.size() != after.size()
        || !singleLink(path)) {
      throw WorkspaceFailure.changed();
    }
    verifyDirectory(path.getParent(), identity(parent));
    try {
      String text = StandardCharsets.UTF_8.newDecoder().decode(bytes.flip()).toString();
      if (text.indexOf('\0') >= 0) {
        throw WorkspaceFailure.invalidText();
      }
      return new WorkspaceFile(before.fileKey(), before.lastModifiedTime(), text);
    } catch (CharacterCodingException invalid) {
      throw WorkspaceFailure.invalidText();
    }
  }

  Map<String, Object> readPage(Path path, int offset) throws IOException {
    try (SecureDirectoryStream<Path> parent = directory(path.getParent())) {
      WorkspaceFile file = read(parent, path);
      if (offset > 0 && versions.containsKey(path)) {
        verifyReadVersion(path, file);
      }
      BoundedToolOutput.TextSlice page = BoundedToolOutput.readText(file.content(), offset);
      // 任意偏移可以作为首次读取，但越过文件末尾的空页不能为编辑建立版本。
      if (offset == 0 || !page.text().isEmpty()) {
        remember(path, file);
      }
      Map<String, Object> result = new HashMap<>();
      result.put("path", path.toString());
      result.put("sha256", file.digest());
      result.put("content", page.text());
      result.put("totalChars", page.totalChars());
      result.put("truncated", page.truncated());
      if (page.truncated()) {
        result.put("nextOffset", page.nextOffset());
      }
      return result;
    }
  }
}
