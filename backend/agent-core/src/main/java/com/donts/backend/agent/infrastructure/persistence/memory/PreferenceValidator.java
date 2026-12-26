package com.donts.backend.agent.infrastructure.persistence.memory;

import com.donts.backend.agent.application.memory.dto.PreferenceEvidence;
import com.donts.backend.agent.application.memory.dto.PreferenceReceipt;
import com.donts.backend.agent.domain.memory.service.PersonalMemoryPolicy;
import com.donts.backend.agent.domain.memory.service.PreferenceTextSanitizer;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.json.JsonUtils;
import java.util.Arrays;
import lombok.AccessLevel;
import lombok.NoArgsConstructor;
import org.apache.commons.lang3.StringUtils;

/** 两端共用的偏好字段校验与主题、场景规范化。账号及消息来源由宿主先行核验。 */
@NoArgsConstructor(access = AccessLevel.PRIVATE)
final class PreferenceValidator {
  /** 主题最大 Unicode 码点数。 */
  static final int TOPIC_LIMIT = PersonalMemoryPolicy.TOPIC_LIMIT;

  /** 适用范围最大 Unicode 码点数。 */
  static final int SCOPE_LIMIT = PersonalMemoryPolicy.SCOPE_LIMIT;

  /** 规则断言最大 Unicode 码点数（匹配数据库 1024 上限并留出安全余量）。 */
  static final int ASSERTION_LIMIT = PersonalMemoryPolicy.ASSERTION_LIMIT;

  /** 可选原话引用最大 Unicode 码点数。 */
  static final int QUOTE_LIMIT = 1024;

  /** 检查完整偏好字段，失败时返回带明确原因的拒绝回执。 */
  static Preparation prepare(PreferenceEvidence evidence) {
    if (evidence == null) {
      return Preparation.rejected("缺少偏好参数。", "请提供简洁主题 topic 与清晰规则正文 assertion。");
    }
    String topic = safeText(evidence.topic(), TOPIC_LIMIT);
    if (topic == null || topic.codePointCount(0, topic.length()) < 2) {
      return Preparation.rejected(
          "topic 长度需在 2–80 字符之间且不得包含凭据或非法字符。", "请提供一个简洁明确的主题词（如“写作风格”“周报格式”）。");
    }
    String scope = null;
    if (StringUtils.isNotBlank(evidence.scope())) {
      scope = safeText(evidence.scope(), SCOPE_LIMIT);
      if (scope == null) {
        return Preparation.rejected(
            "scope 超出 100 字符上限或包含敏感凭据。", "请使用简短范围词（如“周报”“博客”），全局偏好直接省略 scope。");
      }
    }
    String assertion = safeText(evidence.assertion(), ASSERTION_LIMIT);
    if (assertion == null) {
      return Preparation.rejected(
          "assertion 缺失、超出 1000 字符或包含敏感凭据。", "请用 1–1000 字符清晰概括可复用的长期规则，且不得包含密钥或密码。");
    }
    String quote = safeText(evidence.quote(), QUOTE_LIMIT);
    String normalizedTopic = PreferenceTextSanitizer.normalizeKey(topic);
    String normalizedScope = scope == null ? null : PreferenceTextSanitizer.normalizeKey(scope);
    String normalizedAssertion = PreferenceTextSanitizer.normalizeKey(assertion);
    return Preparation.ok(
        new PreparedPreference(
            topic, normalizedTopic, scope, normalizedScope, assertion, normalizedAssertion, quote));
  }

  static String preferenceKey(String normalizedTopic, String normalizedScope) {
    return DigestUtils.sha256Hex(JsonUtils.toJson(Arrays.asList(normalizedTopic, normalizedScope)));
  }

  static String candidatePreferenceKey(PreferenceEvidence evidence) {
    if (evidence == null || StringUtils.isBlank(evidence.topic())) {
      return null;
    }
    String normalizedTopic = PreferenceTextSanitizer.normalizeKey(evidence.topic());
    String normalizedScope =
        StringUtils.isBlank(evidence.scope())
            ? null
            : PreferenceTextSanitizer.normalizeKey(evidence.scope());
    return preferenceKey(normalizedTopic, normalizedScope);
  }

  static String safeText(String value, int limit) {
    return PersonalMemoryPolicy.safeText(value, limit);
  }

  /**
   * 完整偏好参数校验结果。
   *
   * @param preference 通过安全与长度校验的偏好数据
   * @param rejection 校验失败时的结构化拒绝回执
   */
  record Preparation(PreparedPreference preference, PreferenceReceipt rejection) {
    static Preparation ok(PreparedPreference preference) {
      return new Preparation(preference, null);
    }

    static Preparation ofRejection(PreferenceReceipt rejection) {
      return new Preparation(null, rejection);
    }

    static Preparation rejected(String reason, String hint) {
      return new Preparation(null, PreferenceReceipt.rejected(reason, hint));
    }
  }
}
