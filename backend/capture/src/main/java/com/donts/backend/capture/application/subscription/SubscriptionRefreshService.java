package com.donts.backend.capture.application.subscription;

import com.donts.backend.capture.application.subscription.port.SubscriptionReader;
import com.donts.backend.capture.application.subscription.port.SubscriptionReader.ConditionalFetch;
import com.donts.backend.capture.application.subscription.port.SubscriptionRefreshWorkerPort;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionFeed;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionRefresh;
import com.donts.backend.common.error.BusinessException;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.concurrent.atomic.AtomicReference;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

/** 使用短事务领取和完成刷新，外部请求期间只持有可回收的租约。 */
@Service
@RequiredArgsConstructor
public class SubscriptionRefreshService implements SubscriptionRefreshWorkerPort {
  /** 过期已读批次清理的最低间隔，避免空闲轮询每 10 秒开启写事务。 */
  private static final Duration PURGE_INTERVAL = Duration.ofMinutes(10);

  /** 租约领取与条目提交。 */
  private final SubscriptionIngestion ingestion;

  /** 空闲时分批清理过期快照和回执。 */
  private final SubscriptionReadBatches batches;

  /** 事务外读取公开订阅。 */
  private final SubscriptionReader reader;

  /** 用于节流清理频率。 */
  private final Clock clock;

  /** 下一次允许执行过期批次清理的时刻。 */
  private final AtomicReference<Instant> nextPurgeAt = new AtomicReference<>(Instant.MIN);

  @Override
  public boolean runOne(Runnable onClaimed) {
    SubscriptionRefresh refresh = ingestion.claim();
    if (refresh == null) {
      purgeExpiredIfDue();
      return false;
    }
    onClaimed.run();
    boolean notModified = false;
    SubscriptionFeed feed = null;
    String etag = null;
    String lastModified = null;
    String error = null;
    try {
      ConditionalFetch fetched =
          reader.fetch(
              refresh.ownerId(), refresh.feedUrl(), refresh.etag(), refresh.lastModified());
      if (fetched == null) {
        feed = reader.fetch(refresh.ownerId(), refresh.feedUrl());
      } else {
        notModified = fetched.notModified();
        feed = fetched.feed();
        etag = fetched.etag();
        lastModified = fetched.lastModified();
      }
    } catch (BusinessException failure) {
      error = failure.getMessage();
    } catch (RuntimeException _) {
      error = "暂时无法读取订阅，请稍后重试";
    }
    if (!Thread.currentThread().isInterrupted()) {
      ingestion.complete(refresh, notModified, feed, etag, lastModified, error);
    }
    return true;
  }

  private void purgeExpiredIfDue() {
    Instant now = clock.instant();
    Instant scheduled = nextPurgeAt.get();
    if (now.isBefore(scheduled)) {
      return;
    }
    Instant next = now.plus(PURGE_INTERVAL);
    if (!nextPurgeAt.compareAndSet(scheduled, next)) {
      return;
    }
    try {
      batches.purgeExpired();
    } catch (RuntimeException failure) {
      nextPurgeAt.compareAndSet(next, scheduled);
      throw failure;
    }
  }
}
