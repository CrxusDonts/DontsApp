package com.donts.backend.agent.local;

import java.io.IOException;
import java.io.InputStream;
import java.nio.channels.FileChannel;
import java.nio.channels.FileLock;
import java.nio.channels.OverlappingFileLockException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.PosixFilePermissions;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.List;
import java.util.Set;
import lombok.Getter;

/** 一个本机账号持有一个业务库。写锁覆盖整个宿主生命周期，SQL 事务只覆盖一次读取或一次业务变更。 */
final class LocalDatabase implements AutoCloseable {
  /** 已提交 SQL 版本的顺序也是 PRAGMA user_version。这里不扫描或导入外部文件。 */
  private static final List<String> MIGRATIONS =
      List.of(
          "V1__conversations.sql",
          "V2__memory.sql",
          "V3__summaries.sql",
          "V4__approval_calls.sql",
          "V5__model_context.sql",
          "V6__step_calls.sql",
          "V7__delegation_calls.sql",
          "V8__account_models.sql",
          "V9__execution_timeline.sql");

  /** SQLite 应用文件标识，拒绝接管来源不明的文件。 */
  private static final int APPLICATION_ID = 0x44414C31;

  /** 本机账号数据库文件。 */
  private static final String NAME = "agent.db";

  /** 当前账号的私有目录。 */
  @Getter private final Path directory;

  /** 持有会话执行器的唯一宿主，关闭通道时释放进程锁。 */
  private final FileChannel writer;

  /** 保留锁对象，避免同一账号启动两个 Durable 调度宿主。 */
  private final FileLock lock;

  /** 禁止上层持有连接跨模型调用、审批、网络或框架执行。 */
  private final Connection connection;

  /** 一次事务内的数据库操作。
   * @param <T> 事务成功后的返回类型
   */
  @FunctionalInterface
  interface Work<T> {
    T apply(Connection connection) throws SQLException;
  }

  LocalDatabase(Path root) throws IOException {
    if (!root.isAbsolute() || root.getParent() == null || Files.isSymbolicLink(root)) {
      throw new LocalFailure(LocalFailure.STORAGE);
    }
    Files.createDirectories(
        root, PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rwx------")));
    directory = root.toRealPath();
    if (Files.getPosixFilePermissions(directory).stream()
        .anyMatch(p -> !p.name().startsWith("OWNER_"))) {
      throw new LocalFailure(LocalFailure.STORAGE);
    }
    writer =
        FileChannel.open(
            directory.resolve("writer.lock"),
            Set.of(StandardOpenOption.CREATE, StandardOpenOption.WRITE, LinkOption.NOFOLLOW_LINKS),
            PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rw-------")));
    try {
      lock = writer.tryLock();
      if (lock == null) {
        throw new LocalFailure(LocalFailure.BUSY);
      }
      connection = open();
    } catch (OverlappingFileLockException busy) {
      writer.close();
      throw new LocalFailure(LocalFailure.BUSY);
    } catch (IOException | SQLException | RuntimeException failure) {
      writer.close();
      if (failure instanceof LocalFailure known) {
        throw known;
      }
      throw new LocalFailure(LocalFailure.STORAGE);
    }
  }

  private Connection open() throws SQLException, IOException {
    Path file = directory.resolve(NAME);
    for (String suffix : List.of("", "-shm", "-wal", "-journal")) {
      Path part = directory.resolve(NAME + suffix);
      if (Files.exists(part, LinkOption.NOFOLLOW_LINKS)
          && (!Files.isRegularFile(part, LinkOption.NOFOLLOW_LINKS)
              || !Files.getOwner(part).equals(Files.getOwner(directory))
              || !Integer.valueOf(1).equals(Files.getAttribute(part, "unix:nlink"))
              || Files.getPosixFilePermissions(part).stream()
                  .anyMatch(p -> !p.name().startsWith("OWNER_")))) {
        throw new LocalFailure(LocalFailure.STORAGE);
      }
    }
    if (Files.notExists(file, LinkOption.NOFOLLOW_LINKS)) {
      Files.createFile(
          file, PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rw-------")));
    }
    Connection db = DriverManager.getConnection("jdbc:sqlite:" + file.toUri().toASCIIString());
    try (Statement sql = db.createStatement()) {
      sql.execute("PRAGMA trusted_schema=OFF");
      sql.execute("PRAGMA foreign_keys=ON");
      sql.execute("PRAGMA busy_timeout=4000");
      int application = number(sql, "PRAGMA application_id");
      int version = number(sql, "PRAGMA user_version");
      if (version < 0
          || version > MIGRATIONS.size()
          || (application != APPLICATION_ID
              && (application != 0
                  || version != 0
                  || number(sql, "SELECT COUNT(*) FROM sqlite_schema") != 0))) {
        throw new LocalFailure(LocalFailure.STORAGE);
      }
      try (ResultSet mode = sql.executeQuery("PRAGMA journal_mode=WAL")) {
        if (!mode.next() || !"wal".equalsIgnoreCase(mode.getString(1))) {
          throw new LocalFailure(LocalFailure.STORAGE);
        }
      }
      sql.execute("PRAGMA synchronous=FULL");
      sql.execute("PRAGMA secure_delete=ON");
      if (version != MIGRATIONS.size()) {
        migrate(db, version);
      }
      return db;
    } catch (IOException | SQLException | RuntimeException error) {
      db.close();
      throw error;
    }
  }

  private static int number(Statement sql, String query) throws SQLException {
    try (ResultSet rows = sql.executeQuery(query)) {
      if (!rows.next()) {
        throw new LocalFailure(LocalFailure.STORAGE);
      }
      return rows.getInt(1);
    }
  }

  private static void migrate(Connection db, int version) throws SQLException, IOException {
    db.setAutoCommit(false);
    try (Statement sql = db.createStatement()) {
      sql.execute("PRAGMA application_id=" + APPLICATION_ID);
      for (int i = version; i < MIGRATIONS.size(); i++) {
        String path = "/local/db/" + MIGRATIONS.get(i);
        try (InputStream source = LocalDatabase.class.getResourceAsStream(path)) {
          if (source == null) {
            throw new LocalFailure(LocalFailure.STORAGE);
          }
          sql.executeUpdate(new String(source.readAllBytes(), StandardCharsets.UTF_8));
        }
      }
      sql.execute("PRAGMA user_version=" + MIGRATIONS.size());
      db.commit();
      db.setAutoCommit(true);
    } catch (IOException | SQLException | RuntimeException failure) {
      db.rollback();
      throw failure;
    }
  }

  synchronized <T> T read(Work<T> work) {
    return transact(work, false);
  }

  synchronized <T> T write(Work<T> work) {
    return transact(work, true);
  }

  private <T> T transact(Work<T> work, boolean write) {
    if (!lock.isValid()) {
      throw new LocalFailure(LocalFailure.STORAGE);
    }
    try (Statement transaction = connection.createStatement()) {
      transaction.execute(write ? "BEGIN IMMEDIATE" : "BEGIN");
      try {
        T result = work.apply(connection);
        transaction.execute("COMMIT");
        return result;
      } catch (SQLException | RuntimeException | Error failure) {
        transaction.execute("ROLLBACK");
        throw failure;
      }
    } catch (SQLException failure) {
      throw new LocalFailure(LocalFailure.STORAGE);
    }
  }

  static void bind(PreparedStatement statement, Object... values) throws SQLException {
    for (int i = 0; i < values.length; i++) {
      statement.setObject(i + 1, values[i]);
    }
  }

  static int update(Connection db, String sql, Object... values) throws SQLException {
    try (PreparedStatement statement = db.prepareStatement(sql)) {
      bind(statement, values);
      return statement.executeUpdate();
    }
  }

  @Override
  public synchronized void close() throws IOException {
    try {
      connection.close();
    } catch (SQLException failure) {
      throw new IOException("Cannot close local account storage");
    } finally {
      writer.close();
    }
  }
}
