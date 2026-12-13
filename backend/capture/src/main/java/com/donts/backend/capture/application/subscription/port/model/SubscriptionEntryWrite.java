package com.donts.backend.capture.application.subscription.port.model;

import java.time.Instant;
import lombok.Builder;

/** 一次刷新提供的条目和仅在首次写入时使用的默认状态。 */
@Builder
public record SubscriptionEntryWrite(
    String id, SubscriptionItem item, Instant sortAt, int feedPriority, String version) {}
