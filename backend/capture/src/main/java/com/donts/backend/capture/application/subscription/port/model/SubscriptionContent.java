package com.donts.backend.capture.application.subscription.port.model;

/** 独立于已读与星标状态的条目正文版本。 */
public record SubscriptionContent(
    String version, String contentKind, String markdown, String extractedMarkdown) {}
