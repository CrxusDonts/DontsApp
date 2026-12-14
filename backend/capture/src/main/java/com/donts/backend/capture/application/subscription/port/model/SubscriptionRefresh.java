package com.donts.backend.capture.application.subscription.port.model;

import lombok.Builder;

/** 后台刷新获得的持久化租约和网络请求参数。 */
@Builder
public record SubscriptionRefresh(
    String ownerId,
    String sourceId,
    String feedUrl,
    String token,
    int consecutiveFailures,
    String etag,
    String lastModified) {
  public SubscriptionRefresh(
      String ownerId, String sourceId, String feedUrl, String token, int consecutiveFailures) {
    this(ownerId, sourceId, feedUrl, token, consecutiveFailures, null, null);
  }
}
