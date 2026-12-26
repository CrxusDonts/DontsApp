package com.donts.backend.desktop;

import com.donts.backend.agent.domain.task.model.HistoryWindow;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.List;

/** 模型窗口由本轮的原始任务决定。翻页位置、分工完成顺序及后续提问都不改变该任务的历史。 */
final class SqliteHistory {
  private SqliteHistory() {}

  static HistoryWindow forOperation(Connection db, String id, String operation)
      throws SQLException {
    long cutoff = originalOrdinal(db, id, operation);
    return before(db, id, cutoff, SqliteSummaries.before(db, id, cutoff));
  }

  static HistoryWindow before(
      Connection db, String id, long cutoff, SqliteSummaries.Summary summary) throws SQLException {
    long anchor = summary == null ? 0 : summary.anchorOrdinal();
    int total = Math.toIntExact(cutoff - anchor - 1);
    long after = Math.max(anchor, cutoff - HistoryWindow.CANDIDATE_LIMIT - 1);
    List<HistoryWindow.Turn> rows = read(db, id, after, cutoff);
    return HistoryWindow.freeze(rows, total, summary == null ? null : summary.text());
  }

  static long originalOrdinal(Connection db, String id, String operation) throws SQLException {
    try (PreparedStatement query =
        db.prepareStatement(
            """
        SELECT first.ordinal FROM turns active JOIN turns first USING(conversation_id,task_id)
        WHERE active.conversation_id=? AND active.operation_id=? AND first.wake_from IS NULL
        """)) {
      DesktopDatabase.bind(query, id, operation);
      try (ResultSet row = query.executeQuery()) {
        if (!row.next()) {
          throw new DesktopFailure(DesktopFailure.STORAGE);
        }
        return row.getLong(1);
      }
    }
  }

  static List<HistoryWindow.Turn> read(
      Connection db, String id, long afterOrdinal, long beforeOrdinal) throws SQLException {
    return SqliteTimeline.between(db, id, afterOrdinal, beforeOrdinal).exchanges().stream()
        .map(turn -> new HistoryWindow.Turn(turn.exchange(), 1L, List.of()))
        .toList();
  }
}
