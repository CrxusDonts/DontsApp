package com.donts.backend.capture.infrastructure.worker.subscription;

import com.donts.backend.capture.application.subscription.port.SubscriptionRefreshWorkerPort;
import com.donts.backend.capture.infrastructure.worker.CaptureWorkerRunner;
import java.time.Duration;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.stereotype.Component;

/** 复用收集工作线程的虚拟线程并发、轮询与停写开关。 */
@Component
@ConditionalOnProperty(
    name = "backend.capture.workers.enabled",
    havingValue = "true",
    matchIfMissing = true)
public class SubscriptionRefreshRunner extends CaptureWorkerRunner {
  /** 领取及处理单个刷新任务的应用入口。 */
  private final SubscriptionRefreshWorkerPort worker;

  /** 手动刷新本机唤醒。 */
  private final LocalSubscriptionRefreshSignal signal;

  public SubscriptionRefreshRunner(
      SubscriptionRefreshWorkerPort worker, LocalSubscriptionRefreshSignal signal) {
    super("capture-subscription-jobs", "capture-subscription-job-", "订阅刷新");
    this.worker = worker;
    this.signal = signal;
  }

  @Override
  protected boolean runOne(Runnable spawnHelper) {
    return worker.runOne(spawnHelper);
  }

  @Override
  protected void awaitSignal(Duration timeout) throws InterruptedException {
    signal.await(timeout);
  }
}
