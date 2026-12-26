package com.donts.backend.desktop;

import com.donts.backend.common.validation.UuidValidator;
import io.agentscope.durable.SessionBackend;
import io.agentscope.extensions.durable.jdbc.LocalBackend;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.Set;
import lombok.AccessLevel;
import lombok.NoArgsConstructor;
import org.apache.commons.io.file.PathUtils;

/** 每个会话的执行检查点独立存放。目录在账号写锁和项目授权之外，删除会话时可精确移除。 */
@NoArgsConstructor(access = AccessLevel.PRIVATE)
final class DesktopState {
  /** 只打开和删除本机宿主为当前会话创建的目录。 */
  private static final String OWNER = ".conversation";

  /** 官方 LocalBackend 的数据库与对象目录。 */
  private static final Set<String> ENTRIES =
      Set.of(
          OWNER, "durable.db", "durable.db-wal", "durable.db-shm", "durable.db-journal", "objects");

  static SessionBackend open(Path profile, String id) {
    try {
      Path dir = directory(profile, id);
      if (Files.notExists(dir, LinkOption.NOFOLLOW_LINKS)) {
        Files.createDirectory(
            dir,
            PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rwx------")));
        Files.writeString(dir.resolve(OWNER), id, StandardOpenOption.CREATE_NEW);
      }
      verify(dir, id);
      return LocalBackend.open(dir);
    } catch (IOException | RuntimeException failure) {
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
  }

  static void checkOwnership(Path profile, String id) {
    Path dir = directory(profile, id);
    if (Files.exists(dir, LinkOption.NOFOLLOW_LINKS)) {
      try {
        verify(dir, id);
      } catch (IOException error) {
        throw new DesktopFailure(DesktopFailure.STORAGE);
      }
    }
  }

  static void delete(Path profile, String id) throws IOException {
    Path dir = directory(profile, id);
    if (Files.exists(dir, LinkOption.NOFOLLOW_LINKS)) {
      // 若进程在移除最后一个标识文件后退出，已确认属于本次删除的目录只允许为空。
      if (Files.exists(dir.resolve(OWNER), LinkOption.NOFOLLOW_LINKS)) {
        verify(dir, id);
        try (var entries = Files.list(dir)) {
          for (Path entry : entries.toList()) {
            if (!entry.getFileName().toString().equals(OWNER)) {
              PathUtils.delete(entry);
            }
          }
        }
        Files.delete(dir.resolve(OWNER));
      } else if (!Files.isDirectory(dir, LinkOption.NOFOLLOW_LINKS)) {
        throw new IOException("Unexpected desktop state");
      }
      Files.delete(dir);
    }
  }

  private static Path directory(Path profile, String id) {
    return profile.resolve(UuidValidator.requireCanonical(id) + ".durable");
  }

  private static void verify(Path dir, String id) throws IOException {
    Path marker = dir.resolve(OWNER);
    if (!Files.isDirectory(dir, LinkOption.NOFOLLOW_LINKS)
        || !Files.getOwner(dir).equals(Files.getOwner(dir.getParent()))
        || !Files.isRegularFile(marker, LinkOption.NOFOLLOW_LINKS)
        || Files.size(marker) != id.length()
        || !Files.readString(marker).equals(id)
        || Files.getPosixFilePermissions(dir).stream()
            .anyMatch(p -> !p.name().startsWith("OWNER_"))) {
      throw new IOException("Unsafe directory");
    }
    try (java.util.stream.Stream<Path> entries = Files.list(dir)) {
      if (entries.anyMatch(
          path -> Files.isSymbolicLink(path) || !ENTRIES.contains(path.getFileName().toString()))) {
        throw new IOException("Unexpected desktop state");
      }
    }
  }
}
