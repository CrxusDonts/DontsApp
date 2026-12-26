package com.donts.backend.desktop;

import com.donts.backend.agent.application.memory.dto.MemorySettings;
import com.donts.backend.agent.application.memory.dto.PersonalMemory;
import com.donts.backend.agent.application.memory.dto.PreferenceCandidate;
import com.donts.backend.agent.application.memory.dto.PreferenceEvidence;
import com.donts.backend.agent.application.memory.port.PersonalMemoryStore;
import com.donts.backend.agent.domain.memory.service.PersonalMemoryPolicy;
import com.donts.backend.agent.domain.memory.service.PreferenceTextSanitizer;
import com.donts.backend.agent.infrastructure.persistence.memory.PreferenceChange;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.common.validation.UuidValidator;
import com.donts.backend.desktop.Conversation.Grant;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import lombok.RequiredArgsConstructor;

/** 当前账号的个人记忆。模型只能查询已绑定项目，管理命令可按条目标识跨项目维护。 */
@RequiredArgsConstructor
final class SqliteMemory {
  /** 记忆条目与设置的修订号字段。 */
  private static final String REVISION = "revision";

  /** 现有批准或管理命令已过期。 */
  static final String CONFLICT = "operation_conflict";

  /** 限制账号内的有效条目总数。 */
  static final int CAPACITY = 256;

  /** 唯一账号库，写入与审批回执使用同一连接。 */
  private final DesktopDatabase database;

  /** 工作区路径和目录身份都需匹配。 */
  private static final String PROJECT = "workspace=? AND workspace_identity=?";

  /** 查询按最后一次用户确认的先后排序，避免依赖设备时钟。 */
  private static final String SELECT =
      "SELECT id,revision,topic,scope,content,workspace,workspace_identity,changed_revision"
          + " FROM personal_memories";

  /**
   * 一次提议只持有授权范围内的条目，用户批准时按账号修订校验新鲜度。
   *
   * @param root 原始目录授权
   * @param settings 账号开关与修订
   * @param activeCount 整个账号共用同一个容量上限
   * @param items 已按目录与设备身份过滤的有效条目
   */
  record Selection(
      Grant root, MemorySettings settings, int activeCount, List<PreferenceCandidate> items)
      implements PersonalMemoryStore.Scope {
    Selection {
      items = List.copyOf(items);
    }

    PreferenceCandidate require(String id, long revision) {
      return items.stream()
          .filter(item -> item.id().equals(id) && PreferenceChange.current(item, revision))
          .findFirst()
          .orElseThrow(() -> new DesktopFailure(CONFLICT));
    }

    @Override
    public PersonalMemory byTopic(String key) {
      return items.stream()
          .filter(item -> PreferenceChange.topicKey(item).equals(key))
          .map(SqliteMemory::projection)
          .findFirst()
          .orElse(null);
    }

    @Override
    public boolean hasContent(String scope, String normalized, String except) {
      String key = contentKey(scope, normalized);
      return items.stream()
          .filter(item -> !item.id().equals(except))
          .anyMatch(item -> contentKey(item.scope(), item.content()).equals(key));
    }

    @Override
    public String toString() {
      return "Selection[redacted]";
    }
  }

  static PersonalMemory projection(PreferenceCandidate item) {
    return PersonalMemory.builder()
        .id(item.id())
        .revision(item.revision())
        .content(item.content())
        .scope(item.scope())
        .build();
  }

  private static String contentKey(String scope, String content) {
    return DigestUtils.sha256Hex(
        JsonUtils.toJson(
            List.of(
                PreferenceTextSanitizer.normalizeKey(scope),
                PreferenceTextSanitizer.normalizeKey(
                    PreferenceTextSanitizer.normalizeContent(content)))));
  }

  MemorySettings settings() {
    return database.read(SqliteMemory::settings);
  }

  private static MemorySettings settings(Connection connection) throws SQLException {
    try (PreparedStatement query =
            connection.prepareStatement("SELECT enabled,revision FROM memory_settings WHERE id=1");
        ResultSet row = query.executeQuery()) {
      if (!row.next()) {
        throw new DesktopFailure(DesktopFailure.STORAGE);
      }
      return new MemorySettings(row.getBoolean(1), row.getLong(2));
    }
  }

  Selection active(Grant root) {
    return database.read(
        connection -> {
          MemorySettings settings = settings(connection);
          return settings.enabled()
              ? scoped(connection, root, settings)
              : new Selection(root, settings, 0, List.of());
        });
  }

  private static Selection scoped(Connection connection, Grant root, MemorySettings settings)
      throws SQLException {
    int total;
    try (PreparedStatement count =
            connection.prepareStatement("SELECT COUNT(*) FROM personal_memories");
        ResultSet row = count.executeQuery()) {
      if (!row.next() || (total = row.getInt(1)) > CAPACITY) {
        throw new DesktopFailure(DesktopFailure.STORAGE);
      }
    }
    List<PreferenceCandidate> items = new ArrayList<>();
    try (PreparedStatement query =
        connection.prepareStatement(
            SELECT + " WHERE " + PROJECT + " ORDER BY changed_revision DESC")) {
      project(query, 1, root);
      try (ResultSet rows = query.executeQuery()) {
        while (rows.next()) {
          items.add(read(rows, settings.revision()));
        }
      }
    }
    return new Selection(root, settings, total, items);
  }

  private static void project(PreparedStatement stmt, int index, Grant root) throws SQLException {
    if (root != null && (!Path.of(root.path()).isAbsolute() || root.identity().isBlank())) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
    stmt.setString(index, root == null ? "" : root.path());
    stmt.setString(index + 1, root == null ? "" : root.identity());
  }

  private static PreferenceCandidate read(ResultSet row, long revision) throws SQLException {
    PreferenceCandidate item =
        new PreferenceCandidate(
            row.getString("id"),
            row.getLong(REVISION),
            row.getString("topic"),
            row.getString("scope"),
            row.getString("content"));
    if (row.getLong("changed_revision") > revision
        || !UuidValidator.isCanonical(item.id())
        || !safe(item)) {
      throw new DesktopFailure(DesktopFailure.STORAGE);
    }
    return item;
  }

  /** 本机审批预览是逐行纯文本，额外拒绝控制符和格式字符。 */
  private static boolean safe(PreferenceCandidate item) {
    return safe(item.topic(), PersonalMemoryPolicy.TOPIC_LIMIT)
        && (item.scope() == null || safe(item.scope(), PersonalMemoryPolicy.SCOPE_LIMIT))
        && safe(item.content(), PersonalMemoryPolicy.ASSERTION_LIMIT);
  }

  private static boolean safe(String value, int limit) {
    return value != null
        && value.equals(PersonalMemoryPolicy.safeText(value, limit))
        && value
            .codePoints()
            .noneMatch(c -> Character.isISOControl(c) || Character.getType(c) == Character.FORMAT);
  }

  static void validate(PreferenceChange change) {
    if (!change.applies() || change.after() != null && !safe(change.after())) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
  }

  Map<String, Object> view() {
    return database.read(SqliteMemory::view);
  }

  private static Map<String, Object> view(Connection connection) throws SQLException {
    MemorySettings settings = settings(connection);
    List<Map<String, Object>> items = new ArrayList<>();
    try (PreparedStatement query =
            connection.prepareStatement(SELECT + " ORDER BY changed_revision DESC");
        ResultSet rows = query.executeQuery()) {
      while (rows.next()) {
        if (items.size() >= CAPACITY) {
          throw new DesktopFailure(DesktopFailure.STORAGE);
        }
        PreferenceCandidate item = read(rows, settings.revision());
        Map<String, Object> data = new LinkedHashMap<>();
        data.put("id", item.id());
        data.put(REVISION, item.revision());
        data.put("topic", item.topic());
        data.put("scope", item.scope());
        data.put("content", item.content());
        String path = rows.getString("workspace");
        data.put("workspace", path.isEmpty() ? null : path);
        items.add(data);
      }
    }
    return Map.of("enabled", settings.enabled(), REVISION, settings.revision(), "items", items);
  }

  Map<String, Object> configure(long expected, Boolean enabled) {
    return database.write(
        connection -> {
          advance(connection, expected, enabled);
          if (enabled == null) {
            try (PreparedStatement clear =
                connection.prepareStatement("DELETE FROM personal_memories")) {
              clear.executeUpdate();
            }
          }
          return view(connection);
        });
  }

  Map<String, Object> edit(String id, long revision, PreferenceEvidence replacement) {
    return database.write(
        connection -> {
          Grant root;
          try (PreparedStatement query =
              connection.prepareStatement(
                  "SELECT workspace,workspace_identity FROM personal_memories WHERE id=?")) {
            query.setString(1, id);
            try (ResultSet row = query.executeQuery()) {
              if (!row.next()) {
                throw new DesktopFailure(CONFLICT);
              }
              String path = row.getString(1);
              root = path.isEmpty() ? null : new Grant(path, row.getString(2));
            }
          }
          Selection selected = scoped(connection, root, settings(connection));
          PreferenceCandidate previous = selected.require(id, revision);
          PreferenceChange change =
              replacement == null
                  ? PreferenceChange.forget(previous, revision)
                  : PreferenceChange.correct(selected, previous, revision, replacement);
          apply(connection, selected, change);
          return view(connection);
        });
  }

  private static void advance(Connection connection, long revision, Boolean enabled)
      throws SQLException {
    try (PreparedStatement update =
        connection.prepareStatement(
            "UPDATE memory_settings SET enabled=COALESCE(?,enabled),revision=revision+1 WHERE id=1 AND revision=?")) {
      update.setObject(1, enabled);
      update.setLong(2, revision);
      requireOne(update);
    }
  }

  /** 调用方持有账号事务，用户批准时使用提议阶段的修订，不重读后覆盖。 */
  static void apply(Connection connection, Selection selected, PreferenceChange change)
      throws SQLException {
    validate(change);
    advance(connection, selected.settings().revision(), null);
    PreferenceCandidate before = change.before();
    PreferenceCandidate after = change.after();
    if (after == null) {
      try (PreparedStatement delete =
          connection.prepareStatement(
              "DELETE FROM personal_memories WHERE id=? AND revision=? AND " + PROJECT)) {
        delete.setString(1, before.id());
        delete.setLong(2, before.revision());
        project(delete, 3, selected.root());
        requireOne(delete);
      }
      return;
    }
    String sql =
        before == null
            ? "INSERT INTO personal_memories(revision,changed_revision,topic,scope,content,topic_key,content_key,id,workspace,workspace_identity) VALUES(?,?,?,?,?,?,?,?,?,?)"
            : "UPDATE personal_memories SET revision=?,changed_revision=?,topic=?,scope=?,content=?,topic_key=?,content_key=? WHERE id=? AND "
                + PROJECT
                + " AND revision=?";
    try (PreparedStatement write = connection.prepareStatement(sql)) {
      write.setLong(1, after.revision());
      write.setLong(2, Math.incrementExact(selected.settings().revision()));
      write.setString(3, after.topic());
      write.setString(4, after.scope());
      write.setString(5, after.content());
      write.setString(6, PreferenceChange.topicKey(after));
      write.setString(7, contentKey(after.scope(), after.content()));
      write.setString(8, after.id());
      project(write, 9, selected.root());
      if (before != null) {
        write.setLong(11, before.revision());
      }
      requireOne(write);
    }
  }

  private static void requireOne(PreparedStatement mutation) throws SQLException {
    if (mutation.executeUpdate() != 1) {
      throw new DesktopFailure(CONFLICT);
    }
  }
}
