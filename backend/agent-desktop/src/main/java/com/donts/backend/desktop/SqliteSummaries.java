package com.donts.backend.desktop;

import com.donts.backend.agent.application.conversation.CompactionTranscriptFormatter;
import com.donts.backend.agent.application.conversation.CompactionTranscriptFormatter.Transcript;
import com.donts.backend.agent.application.conversation.ConversationContextBudget;
import com.donts.backend.agent.application.conversation.dto.ConversationLastCompactionView;
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import lombok.RequiredArgsConstructor;

/** 同一次显式压缩只读取前一个锚点之后的轮次。准备与确认分属短事务，模型请求不占锁。 */
@RequiredArgsConstructor
final class SqliteSummaries {
  /** 旧操作改参或模型调用期间会话已变化。 */
  private static final String CONFLICT = "operation_conflict";

  /** 账号内当前待压缩对话，不使用客户端加载的消息列表。 */
  private final Conversation current;

  /** 由私有管道签发的幂等操作标识。 */
  private final String operation;

  /** 只记录供应商、模型与保留要求的摘要，不含密钥。 */
  private final String requestHash;

  /**
   * @param anchorOrdinal 已覆盖的最后一条会话序号，包含仅有助手回复的续答
   * @param text 上一份人工触发的摘要
   * @param metrics 用于上下文指示器的摘要信息
   */
  record Summary(long anchorOrdinal, String text, ConversationLastCompactionView metrics) {}

  /**
   * @param previous 用于提交前再次核对已生效的摘要
   * @param history 仅供本次请求压缩的增量
   * @param turns 摘要锚点后的新增轮数
   */
  record Source(Summary previous, Transcript history, int turns) {}

  static Summary before(Connection db, String conversationId, long cutoffOrdinal)
      throws SQLException {
    try (PreparedStatement query =
        db.prepareStatement(
            """
            SELECT anchor_ordinal,summary,compacted_at,compacted_turns,source_chars
            FROM conversation_summaries
            WHERE conversation_id=? AND anchor_ordinal<? ORDER BY anchor_ordinal DESC LIMIT 1
            """)) {
      DesktopDatabase.bind(query, conversationId, cutoffOrdinal);
      try (ResultSet rows = query.executeQuery()) {
        if (!rows.next()) {
          return null;
        }
        String text = rows.getString(2);
        ConversationLastCompactionView metrics =
            ConversationContextBudget.compaction(
                Instant.ofEpochMilli(rows.getLong(3)),
                rows.getInt(4),
                rows.getInt(5),
                text.length());
        return new Summary(rows.getLong(1), text, metrics);
      }
    }
  }

  Map<String, ?> receipt(Connection db) throws SQLException {
    try (PreparedStatement query =
        db.prepareStatement(
            """
            SELECT request_hash,summary,compacted_turns,source_chars FROM conversation_summaries
            WHERE conversation_id=? AND operation_id=?
            """)) {
      DesktopDatabase.bind(query, current.id(), operation);
      try (ResultSet rows = query.executeQuery()) {
        if (!rows.next()) {
          return null;
        }
        if (!requestHash.equals(rows.getString(1))) {
          throw new DesktopFailure(CONFLICT);
        }
        return view(rows.getString(2), rows.getInt(3), rows.getInt(4));
      }
    }
  }

  Source prepare(Connection db) throws SQLException {
    Summary previous = latest(db);
    long after = previous == null ? 0L : previous.anchorOrdinal();
    long before = (long) current.last().ordinal() + 1;
    int count = Math.toIntExact(before - after - 1);
    if (count <= 0) {
      throw new DesktopFailure("history_too_short");
    }
    CompactionTranscriptFormatter formatter =
        new CompactionTranscriptFormatter(previous == null ? null : previous.text(), count);
    while (before > after + 1) {
      long start = Math.max(after, before - HistoryWindow.CANDIDATE_LIMIT - 1);
      List<HistoryWindow.Turn> chunk = SqliteHistory.read(db, current.id(), start, before);
      for (HistoryWindow.Turn item : chunk.reversed()) {
        if (!formatter.prepend(item.exchange())) {
          return new Source(previous, formatter.finish(), count);
        }
      }
      before = start + 1;
    }
    return new Source(previous, formatter.finish(), count);
  }

  Map<String, ?> save(Connection db, Source source, String summary) throws SQLException {
    Map<String, ?> existing = receipt(db);
    if (existing != null) {
      return existing;
    }
    if (!Objects.equals(source.previous(), latest(db))) {
      throw new DesktopFailure(CONFLICT);
    }
    int count = source.turns();
    int chars = source.history().sourceChars();
    DesktopDatabase.update(
        db,
        """
        INSERT INTO conversation_summaries(
          conversation_id,operation_id,request_hash,anchor_ordinal,summary,compacted_at,compacted_turns,source_chars)
        VALUES (?,?,?,?,?,?,?,?)
        """,
        current.id(),
        operation,
        requestHash,
        current.last().ordinal(),
        summary,
        System.currentTimeMillis(),
        count,
        chars);
    return view(summary, count, chars);
  }

  private Summary latest(Connection db) throws SQLException {
    try (PreparedStatement query =
        db.prepareStatement(
            "SELECT 1 FROM conversations WHERE id=? AND revision=? AND deleting=0")) {
      DesktopDatabase.bind(query, current.id(), current.revision());
      try (ResultSet rows = query.executeQuery()) {
        if (!rows.next()) {
          throw new DesktopFailure(CONFLICT);
        }
      }
    }
    return before(db, current.id(), Long.MAX_VALUE);
  }

  private Map<String, ?> view(String text, int turns, int chars) {
    return Map.of(
        "operationId",
        operation,
        "summary",
        text,
        "compactedTurns",
        turns,
        "sourceChars",
        chars,
        "summaryChars",
        text.length());
  }
}
