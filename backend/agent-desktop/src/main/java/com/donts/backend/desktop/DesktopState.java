package com.donts.backend.desktop;

import com.donts.backend.common.validation.UuidValidator;
import io.agentscope.durable.SessionBackend;
import io.agentscope.extensions.durable.jdbc.LocalBackend;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.attribute.PosixFilePermissions;
import lombok.AccessLevel;
import lombok.NoArgsConstructor;
import org.apache.commons.io.file.PathUtils;

/** 每个会话的执行检查点独立存放。目录在账号写锁和项目授权之外，删除会话时可精确移除。 */
@NoArgsConstructor(access = AccessLevel.PRIVATE)
final class DesktopState {

  static SessionBackend open(Path profile, String id) {
    try {
      Path dir = directory(profile, id);
      if (Files.notExists(dir, LinkOption.NOFOLLOW_LINKS)) {
        Files.createDirectory(
            dir,
            PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rwx------")));
      }
      verify(dir);
      return LocalBackend.open(dir);
    } catch (IOException | RuntimeException failure) {
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
  }

  static void delete(Path profile, String id) throws IOException {
    Path dir = directory(profile, id);
    if (Files.exists(dir, LinkOption.NOFOLLOW_LINKS)) {
      verify(dir);
      PathUtils.deleteDirectory(dir);
    }
  }

  private static Path directory(Path profile, String id) {
    return profile.resolve(UuidValidator.requireCanonical(id) + ".durable");
  }

  private static void verify(Path dir) throws IOException {
    if (!Files.isDirectory(dir, LinkOption.NOFOLLOW_LINKS)
        || Files.getPosixFilePermissions(dir).stream()
            .anyMatch(p -> !p.name().startsWith("OWNER_"))) {
      throw new IOException("Unsafe directory");
    }
    try (java.util.stream.Stream<Path> entries = Files.list(dir)) {
      if (entries.anyMatch(Files::isSymbolicLink)) {
        throw new IOException("Unexpected link");
      }
    }
  }
}
