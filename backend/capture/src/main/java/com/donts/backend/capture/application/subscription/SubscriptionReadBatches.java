package com.donts.backend.capture.application.subscription;

import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Batch;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Count;
import com.donts.backend.capture.application.subscription.port.SubscriptionBatchStore;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionBatchState;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionScope;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.validation.UuidValidator;
import java.time.Clock;
import java.time.Duration;
import java.util.UUID;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/** 通过确认快照限定批量范围，撤销仅作用于本次写入后未被单独修改的条目。 */
@Service
@RequiredArgsConstructor
public class SubscriptionReadBatches {
  /** 确认和撤销共用同一回执窗口。 */
  private static final Duration RETENTION = Duration.ofDays(1);

  /** 批次成员集合及写入修订。 */
  private final SubscriptionBatchStore batches;

  /** 同账号的条目状态、目录和刷新原子提交边界。 */
  private final SubscriptionOwnership ownership;

  /** 批次期限的可信时间来源。 */
  private final Clock clock;

  @Transactional
  public Batch preview(String ownerId, SubscriptionScope scope) {
    ownership.lock(ownerId);
    ownership.requireScope(ownerId, scope);
    String id = UUID.randomUUID().toString();
    batches.createBatch(ownerId, id, clock.instant().plus(RETENTION));
    int count = batches.snapshotUnread(ownerId, id, scope);
    return new Batch(id, count);
  }

  @Transactional
  public Count apply(String ownerId, String id) {
    String batchId = UuidValidator.requireCanonical(id);
    ownership.lock(ownerId);
    SubscriptionBatchState batch = requireBatch(ownerId, batchId);
    if (batch.appliedCount() != null) {
      return new Count(batch.appliedCount());
    }
    int count = batches.applyBatchEntries(ownerId, batchId);
    batches.recordApplied(ownerId, batchId, count);
    return new Count(count);
  }

  @Transactional
  public Count undo(String ownerId, String id) {
    String batchId = UuidValidator.requireCanonical(id);
    ownership.lock(ownerId);
    SubscriptionBatchState batch = requireBatch(ownerId, batchId);
    if (batch.undoneCount() != null) {
      return new Count(batch.undoneCount());
    }
    if (batch.appliedCount() == null) {
      return new Count(0);
    }
    int count = batches.undoBatchEntries(ownerId, batchId);
    batches.recordUndone(ownerId, batchId, count);
    return new Count(count);
  }

  @Transactional
  public void purgeExpired() {
    batches.purgeExpired(clock.instant());
  }

  private SubscriptionBatchState requireBatch(String ownerId, String id) {
    SubscriptionBatchState batch = batches.lockBatch(ownerId, id, clock.instant());
    if (batch == null) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    return batch;
  }
}
