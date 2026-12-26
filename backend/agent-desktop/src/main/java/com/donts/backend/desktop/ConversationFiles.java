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
import java.util.concurrent.ConcurrentHashMap;
import java.util.stream.Stream;
import org.apache.commons.lang3.StringUtils;

/** 一份账号目录只允许一个 helper 持有写锁。会话、操作收据和审批状态同文件原子提交。 */
final class ConversationFiles implements DesktopStore {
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

  /** 给本轮回答、工具回执和审批状态预留的空间。 */
  private static final int RECEIPT_RESERVE = 1024 * 1024;

  /** 只缓存列表字段，不在内存里保留所有历史消息和操作。 */
  private final Map<String, Entry> index = new ConcurrentHashMap<>();

  /**
   * @param updatedAt 按更新时间倒序显示
   * @param summary 会话列表的非正文投影
   */
  private record Entry(long updatedAt, Map<String, Object> summary) {}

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

  @Override
  public Path directory() {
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
      try {
        Conversation conversation = require(id);
        if (conversation.last().active()) {
          save(
              conversation.update(
                  conversation.last().finish(Conversation.INTERRUPTED, Conversation.INTERRUPTED)));
        } else {
          index(conversation);
        }
      } catch (DesktopFailure unreadable) {
        // 损坏、未来版本或无法落盘的恢复只影响这一条，保留原件供下次启动重新核对。
        long updated = modifiedAt(file(id));
        index.put(
            id,
            new Entry(
                updated,
                Map.of("id", id, "title", "无法打开的会话", "updatedAt", updated, "unavailable", true)));
      }
    }
  }

  private static long modifiedAt(Path file) {
    try {
      return Files.getLastModifiedTime(file, LinkOption.NOFOLLOW_LINKS).toMillis();
    } catch (IOException inaccessible) {
      return 0L;
    }
  }

  private void index(Conversation conversation) {
    index.put(conversation.id(), new Entry(conversation.updatedAt(), conversation.summary()));
  }

  @Override
  public List<Map<String, Object>> list() {
    return index.values().stream()
        .sorted(Comparator.comparingLong(Entry::updatedAt).reversed())
        .map(Entry::summary)
        .toList();
  }

  @Override
  public Optional<Conversation> load(String id) {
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
          || conversation.turns().isEmpty()
          || conversation.turns().stream()
              .anyMatch(
                  turn ->
                      turn.input() == null
                          || turn.input().text() == null
                          || turn.input().operationId() == null
                          || turn.answer() == null
                          || turn.status() == null
                          || turn.taskId() == null
                          || turn.effects().stream()
                              .anyMatch(effect -> StringUtils.isBlank(effect.state())))) {
        throw new DesktopFailure(DesktopFailure.STORAGE);
      }
      return Optional.of(conversation);
    } catch (IOException | RuntimeException error) {
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
  }

  @Override
  public void admit(Conversation conversation) {
    persist(conversation, RECEIPT_RESERVE);
  }

  @Override
  public void save(Conversation conversation) {
    persist(conversation, 0);
  }

  private void persist(Conversation conversation, int reserve) {
    try {
      Path path = file(conversation.id());
      byte[] payload = JsonUtils.toJson(conversation).getBytes(StandardCharsets.UTF_8);
      if (payload.length > MAX_BYTES - reserve) {
        throw new DesktopFailure("conversation_full");
      }
      if (!lock.isValid()) {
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
        index(conversation);
      } finally {
        Files.deleteIfExists(stage);
      }
    } catch (DesktopFailure error) {
      throw error;
    } catch (IOException | RuntimeException failure) {
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
  }

  @Override
  public void delete(String id) {
    require(id);
    try {
      Files.delete(file(id));
      index.remove(id);
    } catch (IOException error) {
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
  }

  @Override
  public void close() throws IOException {
    channel.close();
  }
}
