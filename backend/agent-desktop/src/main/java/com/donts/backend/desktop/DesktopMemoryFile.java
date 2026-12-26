package com.donts.backend.desktop;

import com.donts.backend.agent.application.memory.dto.PersonalMemory;
import com.donts.backend.agent.application.memory.dto.PreferenceCandidate;
import com.donts.backend.agent.application.memory.dto.PreferenceEvidence;
import com.donts.backend.agent.domain.memory.service.PersonalMemoryPolicy;
import com.donts.backend.agent.domain.memory.service.PreferenceTextSanitizer;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.common.validation.UuidValidator;
import com.donts.backend.desktop.Conversation.Grant;
import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonProperty;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.BasicFileAttributes;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;

/** 与会话共用账号目录及进程写锁。账号开关和所有条目由同一快照原子替换，遗忘不保留旧正文。 */
final class DesktopMemoryFile {
  /** 一份账号的记忆与批准中的变更只在提交时短暂串行。 */
  private final DesktopStore account;

  /** 不能沿用同名新目录中另一个账号的存储。 */
  private final Object directoryKey;

  /** 未原子提交的文件永不作为有效记忆恢复。 */
  private static final String PENDING = ".personal-memory.pending";

  /** 无目录对话也属于当前账号，不能通过面向模型的参数选择其他账号。 */
  private static final String NAME = "personal-memory.json";

  /** 非当前版本只报错，不回退为空文件。 */
  private static final int VERSION = 1;

  /** 约束管理界面一次展示的数量和每次模型调用的读取量。 */
  private static final int CAPACITY = 256;

  /** 文件字节硬上限，不能以单条限制替代整份快照的读取限制。 */
  private static final int MAX_BYTES = 2 * 1024 * 1024;

  /** 管理界面或待批操作需要刷新原始版本。 */
  static final String CONFLICT = "operation_conflict";

  DesktopMemoryFile(DesktopStore account) {
    this.account = account;
    try {
      directoryKey = Objects.requireNonNull(directoryAttributes().fileKey());
    } catch (IOException | RuntimeException failure) {
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
  }

  /**
   * @param root 由会话绑定的目录路径和身份。无目录对话单独成组
   * @param memory 当前修订的记忆正文和用户可见的适用场景
   */
  record Entry(
      @JsonProperty(required = true) @JsonInclude(JsonInclude.Include.ALWAYS) Grant root,
      PreferenceCandidate memory) {
    Entry {
      if (root != null && (!Path.of(root.path()).isAbsolute() || root.identity().isBlank())) {
        throw new DesktopFailure(DesktopFailure.INVALID);
      }
      String topic = memory.topic();
      if (!UuidValidator.isCanonical(memory.id())
          || memory.revision() < 1
          || !valid(topic, PersonalMemoryPolicy.TOPIC_LIMIT)
          || topic.codePointCount(0, topic.length()) < 2
          || (memory.scope() != null && !valid(memory.scope(), PersonalMemoryPolicy.SCOPE_LIMIT))
          || !valid(memory.content(), PersonalMemoryPolicy.ASSERTION_LIMIT)) {
        throw new DesktopFailure(DesktopFailure.INVALID);
      }
    }

    private static boolean valid(String text, int limit) {
      return text != null
          && text.equals(PersonalMemoryPolicy.safeText(text, limit))
          && text.codePoints()
              .noneMatch(
                  c -> Character.isISOControl(c) || Character.getType(c) == Character.FORMAT);
    }

    static Entry propose(Grant root, Entry previous, PreferenceEvidence evidence) {
      PreferenceCandidate old = previous == null ? null : previous.memory();
      PreferenceCandidate next =
          new PreferenceCandidate(
              old == null ? UUID.randomUUID().toString() : old.id(),
              old == null ? 1 : Math.incrementExact(old.revision()),
              old != null && evidence.topic() == null ? old.topic() : evidence.topic(),
              old != null && evidence.scope() == null ? old.scope() : evidence.scope(),
              evidence.assertion());
      return new Entry(root, next);
    }

    PersonalMemory projection() {
      return PersonalMemory.builder()
          .id(memory.id())
          .revision(memory.revision())
          .content(memory.content())
          .scope(memory.scope())
          .build();
    }

    Map<String, Object> view() {
      Map<String, Object> item = new LinkedHashMap<>();
      item.put("id", memory.id());
      item.put("revision", memory.revision());
      item.put("topic", memory.topic());
      item.put("content", memory.content());
      item.put("scope", memory.scope());
      item.put("workspace", root == null ? null : root.path());
      return item;
    }

    /** 同一目录身份与场景内优先命中主题，其次检查其他主题下的重复正文。 */
    Entry duplicateIn(List<Entry> entries) {
      String scope = key(memory.scope());
      String content = contentKey();
      Entry byContent = null;
      for (Entry entry : entries) {
        if (!Objects.equals(root, entry.root) || !scope.equals(key(entry.memory.scope()))) {
          continue;
        }
        if (sameTopic(entry)) {
          return entry;
        }
        if (byContent == null && content.equals(entry.contentKey())) {
          byContent = entry;
        }
      }
      return byContent;
    }

    boolean sameTopic(Entry other) {
      return key(memory.topic()).equals(key(other.memory.topic()));
    }

    private String contentKey() {
      return key(PreferenceTextSanitizer.normalizeContent(memory.content()));
    }

    private static String key(String value) {
      return PreferenceTextSanitizer.normalizeKey(value);
    }

    @Override
    public String toString() {
      return "Entry[redacted]";
    }
  }

  /**
   * @param version 本机文件格式
   * @param revision 账号快照修订，审批和清空均绑定该修订
   * @param enabled 只允许在开启时召回和提议变更
   * @param items 最近更正优先，只存有效条目
   */
  record Snapshot(int version, long revision, boolean enabled, List<Entry> items) {
    Snapshot {
      items = List.copyOf(items);
      if (version != VERSION || revision < 1 || items.size() > CAPACITY) {
        throw new DesktopFailure(DesktopFailure.INVALID);
      }
      Set<String> ids = new HashSet<>();
      for (Entry item : items) {
        if (!ids.add(item.memory().id()) || item.memory().revision() > revision) {
          throw new DesktopFailure(DesktopFailure.INVALID);
        }
      }
    }

    Map<String, Object> view() {
      return Map.of(
          "enabled",
          enabled,
          "revision",
          revision,
          "items",
          items.stream().map(Entry::view).toList());
    }

    List<Entry> active(Grant root) {
      return enabled
          ? items.stream().filter(entry -> Objects.equals(root, entry.root())).toList()
          : List.of();
    }

    Entry require(String id, long expected) {
      return items.stream()
          .filter(e -> e.memory().id().equals(id) && e.memory().revision() == expected)
          .findFirst()
          .orElseThrow(() -> new DesktopFailure(CONFLICT));
    }

    Snapshot configure(long expected, boolean on, boolean clear) {
      if (expected != revision) {
        throw new DesktopFailure(CONFLICT);
      }
      return new Snapshot(version, Math.incrementExact(revision), on, clear ? List.of() : items);
    }

    Snapshot change(Entry before, Entry after) {
      List<Entry> changed = new ArrayList<>(items);
      if (before != null && !changed.remove(before)) {
        throw new DesktopFailure(CONFLICT);
      }
      if (after != null) {
        if (after.duplicateIn(changed) != null) {
          throw new DesktopFailure(DesktopFailure.INVALID);
        }
        changed.addFirst(after);
      }
      return new Snapshot(version, Math.incrementExact(revision), enabled, changed);
    }
  }

  Snapshot read() {
    synchronized (account) {
      try {
        Path file = path();
        // 已持有账号进程写锁和提交锁，残留暂存件只可能来自已终止的写入。
        Path pending = file.resolveSibling(PENDING);
        if (Files.isRegularFile(pending, LinkOption.NOFOLLOW_LINKS)) {
          Files.delete(pending);
        }
        if (Files.notExists(file, LinkOption.NOFOLLOW_LINKS)) {
          return new Snapshot(VERSION, 1, false, List.of());
        }
        BasicFileAttributes attributes =
            Files.readAttributes(file, BasicFileAttributes.class, LinkOption.NOFOLLOW_LINKS);
        if (!attributes.isRegularFile()
            || attributes.size() > MAX_BYTES
            || !Files.getPosixFilePermissions(file, LinkOption.NOFOLLOW_LINKS)
                .equals(PosixFilePermissions.fromString("rw-------"))
            || !Integer.valueOf(1)
                .equals(Files.getAttribute(file, "unix:nlink", LinkOption.NOFOLLOW_LINKS))) {
          throw new DesktopFailure(DesktopFailure.STORAGE);
        }
        try (InputStream input = Files.newInputStream(file, LinkOption.NOFOLLOW_LINKS)) {
          byte[] bytes = input.readNBytes(MAX_BYTES + 1);
          if (bytes.length > MAX_BYTES) {
            throw new DesktopFailure(DesktopFailure.STORAGE);
          }
          return Objects.requireNonNull(
              JsonUtils.fromJson(new ByteArrayInputStream(bytes), Snapshot.class));
        }
      } catch (IOException | RuntimeException failure) {
        throw new DesktopFailure(DesktopFailure.STORAGE);
      }
    }
  }

  private BasicFileAttributes directoryAttributes() throws IOException {
    return Files.readAttributes(
        account.directory(), BasicFileAttributes.class, LinkOption.NOFOLLOW_LINKS);
  }

  private Path path() throws IOException {
    Path directory = account.directory();
    BasicFileAttributes info = directoryAttributes();
    if (!info.isDirectory()
        || !directoryKey.equals(info.fileKey())
        || Files.getPosixFilePermissions(directory, LinkOption.NOFOLLOW_LINKS).stream()
            .anyMatch(p -> !p.name().startsWith("OWNER_"))) {
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
    return directory.resolve(NAME);
  }

  /** 用户确认期间释放存储锁，批准后重读并核对完整快照。 */
  void replace(Snapshot expected, Snapshot next) {
    synchronized (account) {
      if (!read().equals(expected)) {
        throw new DesktopFailure(CONFLICT);
      }
      try {
        Path file = path();
        byte[] payload = JsonUtils.toJson(next).getBytes(StandardCharsets.UTF_8);
        if (payload.length > MAX_BYTES) {
          throw new DesktopFailure(DesktopFailure.INVALID);
        }
        Path stage = file.resolveSibling(PENDING);
        try (FileChannel output =
            FileChannel.open(
                stage,
                Set.of(
                    StandardOpenOption.WRITE,
                    StandardOpenOption.CREATE_NEW,
                    LinkOption.NOFOLLOW_LINKS),
                PosixFilePermissions.asFileAttribute(
                    PosixFilePermissions.fromString("rw-------")))) {
          ByteBuffer bytes = ByteBuffer.wrap(payload);
          while (bytes.hasRemaining()) {
            output.write(bytes);
          }
          output.force(true);
        }
        try {
          Files.move(
              stage, file, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
        } catch (IOException | RuntimeException uncertain) {
          // 移动时发生异常，只有重读到预期的新旧快照才有权报告成功或明确失败。
          Snapshot observed;
          try {
            observed = read();
          } catch (DesktopFailure unreadable) {
            throw new DesktopFailure(DesktopFailure.UNCERTAIN);
          }
          if (!next.equals(observed)) {
            throw new DesktopFailure(
                expected.equals(observed) ? DesktopFailure.STORAGE : DesktopFailure.UNCERTAIN);
          }
        }
      } catch (DesktopFailure failure) {
        throw failure;
      } catch (IOException | RuntimeException failure) {
        throw new DesktopFailure(DesktopFailure.STORAGE);
      }
    }
  }
}
