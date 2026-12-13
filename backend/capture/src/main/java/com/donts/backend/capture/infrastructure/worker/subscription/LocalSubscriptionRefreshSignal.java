package com.donts.backend.capture.infrastructure.worker.subscription;

import com.donts.backend.capture.application.subscription.port.SubscriptionRefreshSignal;
import java.time.Duration;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.TimeUnit;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

/** 只保留一个待处理唤醒，持久化刷新队列承担实际任务状态。 */
@Component
public class LocalSubscriptionRefreshSignal implements SubscriptionRefreshSignal {
  /** 唤醒信号不携带任务，重复提交合并成一次唤醒。 */
  private final ArrayBlockingQueue<Boolean> wake = new ArrayBlockingQueue<>(1);

  @Override
  public void afterCommit() {
    TransactionSynchronizationManager.registerSynchronization(
        new TransactionSynchronization() {
          @Override
          public void afterCommit() {
            wake.offer(Boolean.TRUE);
          }
        });
  }

  void await(Duration timeout) throws InterruptedException {
    wake.poll(timeout.toMillis(), TimeUnit.MILLISECONDS);
  }
}
