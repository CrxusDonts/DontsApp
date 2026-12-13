package com.donts.backend.capture.application.subscription.port.model;

/** 后台刷新获得的持久化租约和网络请求参数。 */
public record SubscriptionRefresh(
    String ownerId, String sourceId, String feedUrl, String token, int consecutiveFailures) {}
