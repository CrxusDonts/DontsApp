package com.donts.backend.agent.local;

import static com.donts.backend.agent.local.LocalDatabase.update;

import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.agent.local.Conversation.Grant;
import com.donts.backend.agent.local.Conversation.Turn;
import com.donts.backend.common.validation.UuidValidator;
import java.io.IOException;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;

/** 业务会话与回执只属于 agent.db。通过公开的执行宿主边界管理每个会话的 Durable 目录。 */
final class SqliteConversations implements LocalStore {
  /** 只扫描两个小型部分索引，不反序列化已结束的对话。 */
  private static final String PENDING =
      """
      SELECT conversation_id,operation_id FROM turns WHERE status IN ('running','awaiting_approval')
      UNION
      SELECT conversation_id,operation_id FROM children WHERE status='running' OR wake_id IS NOT NULL
      """;

  /** 按倒序部分索引取最近的用户消息，避免迟到的后台报告把输入框切回旧选择。 */
  private static final String SELECTION =
      """
      LEFT JOIN tasks m ON m.conversation_id=c.id AND m.task_id=(
        SELECT task_id FROM turns WHERE conversation_id=c.id AND wake_from IS NULL
        ORDER BY ordinal DESC LIMIT 1
      )
      """;

  /** 一个会话只提示一次。主回合必为最新一轮，空闲时取仍有分工的最近一轮。 */
  private static final String LIST =
      """
      WITH pending AS (%s), latest AS (
        SELECT p.conversation_id,MAX(t.ordinal) AS ordinal
        FROM pending p JOIN turns t USING(conversation_id,operation_id)
        GROUP BY p.conversation_id
      )
      SELECT c.id,c.title,c.updated_at,c.workspace,t.task_id,
        m.model_profile_id,m.model_version,m.api_style,m.model,m.model_options,m.model_effective_efforts,
        t.status='awaiting_approval' AND EXISTS (
          SELECT 1 FROM effects e WHERE e.conversation_id=t.conversation_id
          AND e.operation_id=t.operation_id AND e.state='PENDING' AND e.approved IS NULL
        ) AS needs_decision
      FROM conversations c
      LEFT JOIN latest l ON l.conversation_id=c.id
      LEFT JOIN turns t ON t.conversation_id=c.id AND t.ordinal=l.ordinal
      %s
      WHERE c.deleting=0 ORDER BY c.updated_at DESC,c.id
      """
          .formatted(PENDING, SELECTION);

  /** 账号内会话更新的修订号冲突。 */
  private static final String CONFLICT = "operation_conflict";

  /** 同账号所有会话和记忆共用的唯一连接。 */
  private final LocalDatabase database;

  /** @param conversation 会话标识
   * @param operation 受理操作号
   */
  private record Pending(String conversation, String operation) {}

  SqliteConversations(Path directory) throws IOException {
    database = new LocalDatabase(directory);
    try {
      for (String id : database.read(SqliteConversations::deleting)) {
        finishDelete(id);
      }
      for (Pending item : database.read(SqliteConversations::pending)) {
        database.write(
            db -> {
              recover(db, item);
              return null;
            });
      }
    } catch (RuntimeException error) {
      database.close();
      throw error;
    }
  }

  @Override
  public LocalDatabase database() {
    return database;
  }

  private static List<String> deleting(Connection db) throws SQLException {
    List<String> ids = new ArrayList<>();
    try (PreparedStatement query =
            db.prepareStatement("SELECT id FROM conversations WHERE deleting=1");
        ResultSet rows = query.executeQuery()) {
      while (rows.next()) {
        ids.add(rows.getString(1));
      }
    }
    return ids;
  }

  private static List<Pending> pending(Connection db) throws SQLException {
    List<Pending> items = new ArrayList<>();
    try (PreparedStatement query = db.prepareStatement(PENDING);
        ResultSet rows = query.executeQuery()) {
      while (rows.next()) {
        items.add(new Pending(rows.getString(1), rows.getString(2)));
      }
    }
    return items;
  }

  private static void recover(Connection db, Pending item) throws SQLException {
    Turn before =
        SqliteTimeline.single(db, item.conversation(), item.operation()).load().getFirst();
    long now = System.currentTimeMillis();
    Turn next = before.recover(now);
    if (next != before) {
      SqliteTurnWriter writer = new SqliteTurnWriter(db, item.conversation());
      writer.write(before, next);
      update(
          db,
          "UPDATE conversations SET revision=revision+1,updated_at=? WHERE id=?",
          now,
          item.conversation());
    }
  }

  @Override
  public List<Map<String, Object>> list() {
    return database.read(
        db -> {
          List<Map<String, Object>> items = new ArrayList<>();
          try (PreparedStatement query = db.prepareStatement(LIST);
              ResultSet rows = query.executeQuery()) {
            while (rows.next()) {
              Map<String, Object> summary =
                  Conversation.summary(
                      rows.getString(1),
                      rows.getString(2),
                      rows.getLong(3),
                      rows.getString(4),
                      SqliteTimeline.model(rows));
              String taskId = rows.getString("task_id");
              if (taskId != null) {
                summary.put(
                    "attention",
                    List.of(Conversation.attention(taskId, rows.getBoolean("needs_decision"))));
              }
              items.add(summary);
            }
          }
          return items;
        });
  }

  @Override
  public Optional<Conversation> load(String id) {
    UuidValidator.requireCanonical(id);
    return database.read(
        db -> {
          try (PreparedStatement query =
              db.prepareStatement(
                  """
                  SELECT c.revision,c.updated_at,c.workspace,c.workspace_identity,c.title,
                    m.model_profile_id,m.model_version,m.api_style,m.model,m.model_options,m.model_effective_efforts
                  FROM conversations c %s WHERE c.id=? AND c.deleting=0
                  """
                      .formatted(SELECTION))) {
            query.setString(1, id);
            try (ResultSet row = query.executeQuery()) {
              if (!row.next()) {
                return Optional.empty();
              }
              Grant root =
                  row.getString(3) == null ? null : new Grant(row.getString(3), row.getString(4));
              List<Turn> turns = SqliteTimeline.current(db, id).load();
              if (turns.isEmpty()) {
                throw new LocalFailure(LocalFailure.STORAGE);
              }
              Conversation conversation =
                  Conversation.builder()
                      .revision(row.getLong(1))
                      .id(id)
                      .root(root)
                      .updatedAt(row.getLong(2))
                      .title(row.getString(5))
                      .selection(SqliteTimeline.model(row))
                      .turns(turns)
                      .build();
              return Optional.of(conversation);
            }
          }
        });
  }

  @Override
  public Optional<Admission> admission(String id, String operation) {
    return database.read(
        db -> {
          try (PreparedStatement query =
              db.prepareStatement(
                  """
                  SELECT t.operation_id,t.wake_from,a.* FROM turns t JOIN tasks a USING(conversation_id,task_id)
                  WHERE t.conversation_id=? AND t.operation_id=?
                  """)) {
            LocalDatabase.bind(query, id, operation);
            try (ResultSet row = query.executeQuery()) {
              return row.next()
                  ? Optional.of(
                      new Admission(
                          SqliteTimeline.input(row),
                          row.getString("task_id"),
                          row.getString("wake_from") != null))
                  : Optional.empty();
            }
          }
        });
  }

  @Override
  public List<Turn> earlier(String id, String beforeOperation) {
    return database.read(
        db -> {
          try (PreparedStatement query =
              db.prepareStatement(
                  """
                  SELECT t.ordinal FROM turns t JOIN conversations c ON c.id=t.conversation_id
                  WHERE c.id=? AND t.operation_id=? AND c.deleting=0
                  """)) {
            LocalDatabase.bind(query, id, beforeOperation);
            try (ResultSet row = query.executeQuery()) {
              if (!row.next()) {
                throw new LocalFailure("not_found");
              }
              long before = row.getLong(1);
              return SqliteTimeline.between(db, id, before - Conversation.PAGE_SIZE - 1, before)
                  .load();
            }
          }
        });
  }

  @Override
  public HistoryWindow history(String id, String operation) {
    return database.read(db -> SqliteHistory.forOperation(db, id, operation));
  }

  @Override
  public void admit(Conversation next) {
    UuidValidator.requireCanonical(next.id());
    database.write(
        db -> {
          int added =
              update(
                  db,
                  """
                  INSERT INTO conversations(id,title,workspace,workspace_identity,updated_at,revision)
                  VALUES(?,?,?,?,?,?) ON CONFLICT(id) DO NOTHING
                  """,
                  next.id(),
                  next.title(),
                  next.workspace(),
                  next.root() == null ? null : next.root().identity(),
                  next.updatedAt(),
                  next.revision());
          if (added != 1) {
            throw new LocalFailure(CONFLICT);
          }
          SqliteTurnWriter writer = new SqliteTurnWriter(db, next.id());
          for (Turn turn : next.turns()) {
            writer.write(null, turn);
          }
          return null;
        });
  }

  @Override
  public void save(
      Conversation previous,
      Conversation next,
      Turn replacement,
      LocalDatabase.Work<Void> mutation) {
    if (!previous.id().equals(next.id())
        || !Objects.equals(previous.root(), next.root())
        || next.revision() != previous.revision() + 1
        || next.last().ordinal() < previous.last().ordinal()) {
      throw new LocalFailure(CONFLICT);
    }
    database.write(
        db -> {
          int changed =
              update(
                  db,
                  """
                  UPDATE conversations SET updated_at=?,revision=? WHERE id=? AND revision=? AND deleting=0
                  """,
                  next.updatedAt(),
                  next.revision(),
                  next.id(),
                  previous.revision());
          if (changed != 1) {
            throw new LocalFailure(CONFLICT);
          }
          SqliteTurnWriter writer = new SqliteTurnWriter(db, next.id());
          if (replacement != null) {
            writer.write(previous.operation(replacement.operation()), replacement);
          }
          if (next.last().ordinal() != previous.last().ordinal()) {
            writer.write(null, next.last());
          }
          if (mutation != null) {
            mutation.apply(db);
          }
          return null;
        });
  }

  @Override
  public void delete(String id) {
    UuidValidator.requireCanonical(id);
    LocalState.checkOwnership(directory(), id);
    int marked =
        database.write(
            db -> {
              try (PreparedStatement active =
                  db.prepareStatement(
                      """
                      SELECT 1 FROM turns WHERE conversation_id=? AND status IN ('running','awaiting_approval')
                      UNION ALL
                      SELECT 1 FROM children WHERE conversation_id=? AND (status='running' OR wake_id IS NOT NULL)
                      LIMIT 1
                      """)) {
                LocalDatabase.bind(active, id, id);
                try (ResultSet rows = active.executeQuery()) {
                  if (rows.next()) {
                    throw new LocalFailure(LocalFailure.BUSY);
                  }
                }
              }
              return update(
                  db, "UPDATE conversations SET deleting=1,revision=revision+1 WHERE id=?", id);
            });
    if (marked == 1) {
      finishDelete(id);
    }
  }

  /** 先记下用户的删除意图，再移除已关闭的执行目录。任一步骤崩溃都可按同一标记继续。 */
  private void finishDelete(String id) {
    try {
      LocalState.delete(directory(), id);
    } catch (IOException failure) {
      throw new LocalFailure(LocalFailure.STORAGE);
    }
    database.write(db -> update(db, "DELETE FROM conversations WHERE id=? AND deleting=1", id));
  }

  @Override
  public void close() throws IOException {
    database.close();
  }
}
