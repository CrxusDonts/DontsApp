package com.donts.backend.capture.application.subscription.port.model;

import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.common.validation.UuidValidator;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.Base64;

/** 绑定账号和筛选范围的分页位置，使用首次入库时确定的排序时间。 */
public record SubscriptionCursor(String scopeKey, Instant sortAt, Integer feedPriority, String id) {
  /** 允许的编码游标最大长度。 */
  private static final int MAX_ENCODED_LENGTH = 512;

  /** 解析器支持的源发布时间边界，额外容纳时区偏移。 */
  private static final Instant EARLIEST = Instant.parse("0000-01-01T00:00:00Z");

  /** 游标只接受可从真正条目生成的日期范围。 */
  private static final Instant LATEST = Instant.parse("+10001-01-01T00:00:00Z");

  public static String scopeKey(String ownerId, SubscriptionScope scope) {
    return DigestUtils.sha256Hex(ownerId + ":" + JsonUtils.toCanonicalJson(scope));
  }

  public static SubscriptionCursor decode(String encoded, String scopeKey) {
    if (encoded == null) {
      return null;
    }
    if (encoded.length() > MAX_ENCODED_LENGTH) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    try {
      byte[] bytes = Base64.getUrlDecoder().decode(encoded);
      String json = new String(bytes, StandardCharsets.UTF_8);
      SubscriptionCursor cursor = JsonUtils.fromJson(json, SubscriptionCursor.class);
      if (cursor == null
          || !scopeKey.equals(cursor.scopeKey())
          || cursor.sortAt() == null
          || cursor.feedPriority() == null
          || cursor.feedPriority() < 0
          || cursor.sortAt().isBefore(EARLIEST)
          || !cursor.sortAt().isBefore(LATEST)
          || !UuidValidator.isCanonical(cursor.id())) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
      return cursor;
    } catch (RuntimeException _) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
  }

  public String encode() {
    String json = JsonUtils.toCanonicalJson(this);
    return Base64.getUrlEncoder()
        .withoutPadding()
        .encodeToString(json.getBytes(StandardCharsets.UTF_8));
  }
}
