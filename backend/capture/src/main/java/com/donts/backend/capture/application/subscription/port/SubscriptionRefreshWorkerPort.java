package com.donts.backend.capture.application.subscription.port;

/** 后台工作线程调用的单步调度入口。 */
public interface SubscriptionRefreshWorkerPort {
  boolean runOne(Runnable onClaimed);
}
