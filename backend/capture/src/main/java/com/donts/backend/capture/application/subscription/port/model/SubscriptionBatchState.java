package com.donts.backend.capture.application.subscription.port.model;

/** 批次回执保留首次应用与撤销的数量，以便安全重试。 */
public record SubscriptionBatchState(String id, Integer appliedCount, Integer undoneCount) {}
