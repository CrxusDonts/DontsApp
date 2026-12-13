package com.donts.backend.capture.application.subscription.port;

/** 手动刷新提交后可以立即唤醒当前进程，其他实例仍按持久化队列轮询。 */
public interface SubscriptionRefreshSignal {
  void afterCommit();
}
