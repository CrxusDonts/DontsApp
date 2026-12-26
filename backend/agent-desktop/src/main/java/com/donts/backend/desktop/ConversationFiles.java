package com.donts.backend.desktop;

import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.common.validation.UuidValidator;
import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.channels.FileLock;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.stream.Stream;

/** 一份账号目录只允许一个 helper 持有写锁。会话、操作收据和审批状态同文件原子提交。 */
final class ConversationFiles implements AutoCloseable {
  /** 本机的用户私有目录。 */
  private final Path directory;

  /** 操作系统文件锁，进程崩溃后由系统释放。 */
  private final FileChannel channel;

  /** 存续期间保持持有。 */
  private final FileLock lock;

  /** 会话文件后缀。 */
  private static final String SUFFIX = ".json";

  /** 避免加载意外大文件耗尽本机内存。 */
  private static final int MAX_BYTES = 16 * 1024 * 1024;

  ConversationFiles(Path root) throws IOException {
    if (!root.isAbsolute() || Files.isSymbolicLink(root) || root.getParent() == null) {
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
    Files.createDirectories(
        root, PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rwx------")));
    directory = root.toRealPath();
    if (Files.getPosixFilePermissions(directory).stream()
        .anyMatch(p -> !p.name().startsWith("OWNER_"))) {
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
    channel =
        FileChannel.open(
            directory.resolve("writer.lock"),
            Set.of(StandardOpenOption.CREATE, StandardOpenOption.WRITE, LinkOption.NOFOLLOW_LINKS),
            PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rw-------")));
    try {
      lock = channel.tryLock();
      if (lock == null) {
        throw new DesktopFailure(DesktopFailure.BUSY);
      }
      recover();
    } catch (RuntimeException | IOException failure) {
      channel.close();
      throw failure;
    }
  }

  Path directory() {
    return directory;
  }

  private Path file(String id) {
    if (!UuidValidator.isCanonical(id)) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
    return directory.resolve(id + SUFFIX);
  }

  private List<String> ids() throws IOException {
    try (Stream<Path> files = Files.list(directory)) {
      return files
          .map(f -> f.getFileName().toString())
          .filter(s -> s.endsWith(SUFFIX))
          .map(s -> s.substring(0, s.length() - SUFFIX.length()))
          .filter(UuidValidator::isCanonical)
          .toList();
    }
  }

  private void recover() throws IOException {
    for (String id : ids()) {
      Conversation conversation = require(id);
      if (conversation.last().active()) {
        save(
            conversation.update(
                conversation.last().finish(Conversation.INTERRUPTED, Conversation.INTERRUPTED)));
      }
    }
  }

  List<Map<String, Object>> list() {
    try {
      return ids().stream()
          .map(this::require)
          .sorted(Comparator.comparingLong(Conversation::updatedAt).reversed())
          .map(Conversation::summary)
          .toList();
    } catch (IOException error) {
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
  }

  Conversation require(String id) {
    return load(id).orElseThrow(() -> new DesktopFailure("not_found"));
  }

  Optional<Conversation> load(String id) {
    Path path = file(id);
    if (Files.notExists(path, LinkOption.NOFOLLOW_LINKS)) {
      return Optional.empty();
    }
    if (!Files.isRegularFile(path, LinkOption.NOFOLLOW_LINKS)) {
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
    try (InputStream input = Files.newInputStream(path, LinkOption.NOFOLLOW_LINKS)) {
      if (Files.size(path) > MAX_BYTES) {
        throw new DesktopFailure(DesktopFailure.STORAGE);
      }
      Conversation conversation = JsonUtils.fromJson(input, Conversation.class);
      if (conversation.version() != Conversation.VERSION
          || !id.equals(conversation.id())
          || conversation.turns().isEmpty()) {
        throw new DesktopFailure(DesktopFailure.STORAGE);
      }
      return Optional.of(conversation);
    } catch (IOException | RuntimeException error) {
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
  }

  void save(Conversation conversation) {
    try {
      Path path = file(conversation.id());
      byte[] payload = JsonUtils.toJson(conversation).getBytes(StandardCharsets.UTF_8);
      if (!lock.isValid() || payload.length > MAX_BYTES) {
        throw new DesktopFailure(DesktopFailure.STORAGE);
      }
      Path stage =
          Files.createTempFile(
              directory,
              ".pending-",
              ".tmp",
              PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rw-------")));
      try {
        try (FileChannel output =
            FileChannel.open(stage, StandardOpenOption.WRITE, LinkOption.NOFOLLOW_LINKS)) {
          ByteBuffer bytes = ByteBuffer.wrap(payload);
          while (bytes.hasRemaining()) {
            output.write(bytes);
          }
          output.force(true);
        }
        Files.move(
            stage, path, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
      } finally {
        Files.deleteIfExists(stage);
      }
    } catch (IOException | RuntimeException failure) {
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
  }

  void delete(String id) {
    require(id);
    try {
      Files.delete(file(id));
    } catch (IOException error) {
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
  }

  @Override
  public void close() throws IOException {
    channel.close();
  }
}
