package com.donts.backend.agent.domain.memory.service;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.security.SecretRedactor;

/** 长期个人记忆正文校验策略：限制码点长度并拒绝非法字符与敏感凭据。 */
public final class PersonalMemoryPolicy {
  /** 偏好主题最大长度，按 Unicode 码点计。 */
  public static final int TOPIC_LIMIT = 80;

  /** 偏好适用场景最大长度。 */
  public static final int SCOPE_LIMIT = 100;

  /** 单条规则正文最大长度。 */
  public static final int ASSERTION_LIMIT = 1000;

  private PersonalMemoryPolicy() {}

  /** 工具和存储使用相同的敏感信息限制，返回去除首尾空白后的值。 */
  public static String safeText(String value, int limit) {
    if (!accepts(value)) {
      return null;
    }
    String text = value.strip();
    return text.codePointCount(0, text.length()) <= limit ? text : null;
  }

  public static String content(String value) {
    // 先按 Unicode 码点限制规模并拒绝非法字符和凭据，再规范化用户确认的记忆正文。
    if (!accepts(value)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return value.strip();
  }

  public static boolean accepts(String value) {
    return isSafeText(value) && value.codePointCount(0, value.length()) <= 1024;
  }

  /**
   * 校验文本不含控制空字节、非法代理项与敏感凭据/签名链接（不限制单条记忆长度，供后台长消息清洗复用）。
   *
   * @param value 待检文本
   * @return 不含非法字符与敏感凭据时返回 {@code true}
   */
  public static boolean isSafeText(String value) {
    return value != null
        && !value.isBlank()
        && value.codePoints().noneMatch(c -> c == 0 || (c >= 0xD800 && c <= 0xDFFF))
        && !SecretRedactor.containsSecret(value);
  }
}
