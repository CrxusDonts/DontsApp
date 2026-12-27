package com.donts.backend.agent.local;

import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.json.JsonUtils;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.util.List;
import lombok.RequiredArgsConstructor;

/** 仅接收原操作、同一账号模型版本由服务端返回且已有回执的私有推理信息。 */
@RequiredArgsConstructor
final class SqliteModelContext {
  /** 账号、会话和操作按宿主原始授权隔离。 */
  private final LocalRun run;

  private String fingerprint(String kind, Object value) {
    Conversation.Input input = run.turn().input();
    String evidence =
        JsonUtils.toCanonicalJson(
            List.of(
                run.lease().conversationId(),
                input.operationId(),
                input.model().profileId(),
                input.model().version(),
                kind,
                value));
    return DigestUtils.sha256Hex(evidence);
  }

  void remember(String kind, Object value) {
    String hash = fingerprint(kind, value);
    run.database()
        .write(
            db ->
                LocalDatabase.update(
                    db,
                    "INSERT INTO model_context(conversation_id, operation_id, fingerprint) VALUES(?,?,?) ON CONFLICT DO NOTHING",
                    run.lease().conversationId(),
                    run.getOperationId(),
                    hash));
  }

  boolean matches(String kind, Object value) {
    String hash = fingerprint(kind, value);
    return run.database()
        .read(
            db -> {
              try (PreparedStatement statement =
                  db.prepareStatement(
                      "SELECT 1 FROM model_context WHERE conversation_id=? AND operation_id=? AND fingerprint=?")) {
                LocalDatabase.bind(
                    statement, run.lease().conversationId(), run.getOperationId(), hash);
                try (ResultSet row = statement.executeQuery()) {
                  return row.next();
                }
              }
            });
  }
}
