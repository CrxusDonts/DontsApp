package com.donts.backend.capture.application.subscription.port.model;

import java.time.Instant;
import lombok.Builder;

/** 源内的稳定标识和内容，不包含账号阅读状态。 */
@Builder
public record SubscriptionItem(
    String key,
    String title,
    String author,
    String url,
    Instant publishedAt,
    String contentKind,
    String markdown,
    String preview) {}
