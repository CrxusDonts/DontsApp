package com.donts.backend.capture.application.subscription.port.model;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.sql.SqlPatterns;
import com.donts.backend.common.validation.UuidValidator;
import org.apache.commons.lang3.StringUtils;

/** 列表和批量已读共享的账号内查询范围。 */
public record SubscriptionScope(
    String view, String sourceId, String groupId, boolean archived, String query) {
  /** 允许的搜索关键词最大码点数。 */
  private static final int MAX_QUERY_CODE_POINTS = 200;

  public SubscriptionScope(String view, String sourceId, String groupId, boolean archived) {
    this(view, sourceId, groupId, archived, null);
  }

  public SubscriptionScope {
    if (view == null
        || !switch (view) {
          case "all", "unread", "starred" -> true;
          default -> false;
        }
        || sourceId != null && groupId != null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    if (sourceId != null) {
      sourceId = UuidValidator.requireCanonical(sourceId);
    }
    if (groupId != null) {
      groupId = UuidValidator.requireCanonical(groupId);
    }
    query = StringUtils.stripToNull(query);
    if (query != null && query.codePointCount(0, query.length()) > MAX_QUERY_CODE_POINTS) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
  }

  /** 返回用于 MyBatis {@code LIKE ... ESCAPE '\'} 的小写包含模式，无搜索词时返回 null。 */
  public String queryLikePattern() {
    return query == null ? null : SqlPatterns.containsLike(query);
  }
}
