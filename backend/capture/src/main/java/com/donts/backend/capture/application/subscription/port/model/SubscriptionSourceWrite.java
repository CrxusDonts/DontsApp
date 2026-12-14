package com.donts.backend.capture.application.subscription.port.model;

import java.time.Instant;
import lombok.Builder;

/** 标准订阅地址、抓取元数据和首次调度。 */
@Builder
public record SubscriptionSourceWrite(
    String ownerId,
    String id,
    String feedKey,
    SubscriptionFeed feed,
    String groupId,
    String etag,
    String lastModified,
    Instant now,
    Instant nextRefreshAt) {}
