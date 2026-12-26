package com.donts.backend.desktop;

import com.donts.backend.common.json.JsonUtils;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.util.HexFormat;
import java.util.List;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import lombok.RequiredArgsConstructor;

/** 只有原操作、同一模型和用户重新提供的同一凭据才能使用已验证的供应商上下文。 */
@RequiredArgsConstructor
final class SqliteModelContext {
  /** 账号、会话和操作按宿主原始授权隔离。 */
  private final LocalRun run;

  /** 凭据仅用于本地验证。即使更换后仍选同名模型，也不沿用另一账号的思考签名。 */
  private final String credential;

  private String fingerprint(String kind, Object value) {
    Conversation.Input input = run.turn().input();
    String evidence =
        JsonUtils.toCanonicalJson(
            List.of(
                run.lease().conversationId(),
                input.operationId(),
                input.provider(),
                input.model(),
                kind,
                value));
    try {
      Mac mac = Mac.getInstance("HmacSHA256");
      mac.init(new SecretKeySpec(credential.getBytes(StandardCharsets.UTF_8), mac.getAlgorithm()));
      return HexFormat.of().formatHex(mac.doFinal(evidence.getBytes(StandardCharsets.UTF_8)));
    } catch (GeneralSecurityException failure) {
      throw new DesktopFailure(DesktopFailure.AUTH);
    }
  }

  void remember(String kind, Object value) {
    String hash = fingerprint(kind, value);
    run.database()
        .write(
            db ->
                DesktopDatabase.update(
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
                DesktopDatabase.bind(
                    statement, run.lease().conversationId(), run.getOperationId(), hash);
                try (ResultSet row = statement.executeQuery()) {
                  return row.next();
                }
              }
            });
  }
}
