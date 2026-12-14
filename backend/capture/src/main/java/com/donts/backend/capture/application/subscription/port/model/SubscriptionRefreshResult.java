package com.donts.backend.capture.application.subscription.port.model;

import java.time.Instant;
import lombok.Builder;

/** 仅当前租约可以提交的下一次调度与抓取结果。 */
@Builder
public record SubscriptionRefreshResult(
    SubscriptionRefresh refresh,
    boolean notModified,
    SubscriptionFeed feed,
    String etag,
    String lastModified,
    Instant now,
    Instant nextRefreshAt,
    String error,
    int consecutiveFailures) {}
