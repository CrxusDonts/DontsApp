package com.donts.backend.capture.application.subscription.port;

import com.donts.backend.capture.application.subscription.port.model.SubscriptionBatchState;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionScope;
import java.time.Instant;

/** 确认前的未读快照和可重试的应用与撤销回执。 */
public interface SubscriptionBatchStore {
  void createBatch(String ownerId, String id, Instant expiresAt);

  int snapshotUnread(String ownerId, String id, SubscriptionScope scope);

  SubscriptionBatchState lockBatch(String ownerId, String id, Instant now);

  void purgeExpired(Instant now);

  int applyBatchEntries(String ownerId, String id);

  int undoBatchEntries(String ownerId, String id);

  void recordApplied(String ownerId, String id, int count);

  void recordUndone(String ownerId, String id, int count);
}
