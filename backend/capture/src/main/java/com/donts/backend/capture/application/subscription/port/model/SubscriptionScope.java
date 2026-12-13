package com.donts.backend.capture.application.subscription.port.model;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.validation.UuidValidator;

/** 列表和批量已读共享的账号内查询范围。 */
public record SubscriptionScope(String view, String sourceId, String groupId, boolean archived) {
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
  }
}
