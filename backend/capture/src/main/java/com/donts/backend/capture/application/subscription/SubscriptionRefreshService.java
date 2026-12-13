package com.donts.backend.capture.application.subscription;

import com.donts.backend.capture.application.subscription.port.SubscriptionReader;
import com.donts.backend.capture.application.subscription.port.SubscriptionRefreshWorkerPort;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionFeed;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionRefresh;
import com.donts.backend.common.error.BusinessException;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

/** 使用短事务领取和完成刷新，外部请求期间只持有可回收的租约。 */
@Service
@RequiredArgsConstructor
public class SubscriptionRefreshService implements SubscriptionRefreshWorkerPort {
  /** 租约领取与条目提交。 */
  private final SubscriptionIngestion ingestion;

  /** 空闲时分批清理过期快照和回执。 */
  private final SubscriptionReadBatches batches;

  /** 事务外读取公开订阅。 */
  private final SubscriptionReader reader;

  @Override
  public boolean runOne(Runnable onClaimed) {
    SubscriptionRefresh refresh = ingestion.claim();
    if (refresh == null) {
      batches.purgeExpired();
      return false;
    }
    onClaimed.run();
    SubscriptionFeed feed = null;
    String error = null;
    try {
      feed = reader.fetch(refresh.ownerId(), refresh.feedUrl());
    } catch (BusinessException failure) {
      error = failure.getMessage();
    } catch (RuntimeException _) {
      error = "暂时无法读取订阅，请稍后重试";
    }
    if (!Thread.currentThread().isInterrupted()) {
      ingestion.complete(refresh, feed, error);
    }
    return true;
  }
}
