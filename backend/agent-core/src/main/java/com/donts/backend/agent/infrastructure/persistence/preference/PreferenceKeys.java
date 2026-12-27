package com.donts.backend.agent.infrastructure.persistence.preference;

import com.donts.backend.agent.domain.memory.model.PreferenceCandidate;
import com.donts.backend.agent.domain.memory.service.PreferenceTextSanitizer;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.json.JsonUtils;
import java.util.Arrays;
import lombok.AccessLevel;
import lombok.NoArgsConstructor;

/** SQLite 和 PostgreSQL 共用的主题索引编码。无范围时保留 JSON null，避免与空串混同。 */
@NoArgsConstructor(access = AccessLevel.PRIVATE)
public final class PreferenceKeys {
  public static String of(String normalizedTopic, String normalizedScope) {
    return DigestUtils.sha256Hex(JsonUtils.toJson(Arrays.asList(normalizedTopic, normalizedScope)));
  }

  public static String of(PreferenceCandidate entry) {
    return of(
        PreferenceTextSanitizer.normalizeKey(entry.topic()),
        entry.scope() == null ? null : PreferenceTextSanitizer.normalizeKey(entry.scope()));
  }

  public static String content(PreferenceCandidate entry) {
    return DigestUtils.sha256Hex(
        JsonUtils.toJson(PreferenceTextSanitizer.contentKey(entry.scope(), entry.content())));
  }
}
