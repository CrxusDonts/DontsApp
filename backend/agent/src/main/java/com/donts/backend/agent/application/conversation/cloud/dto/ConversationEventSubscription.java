package com.donts.backend.agent.application.conversation.cloud.dto;

import java.time.Duration;

/** 对话事件流进程内唤醒订阅句柄，向接口层隐藏底层观察者端口类型。 */
public interface ConversationEventSubscription extends AutoCloseable {
  /**
   * 阻塞等待新事件或直到超时返回。
   *
   * @param timeout 最长等待时长
   * @return 等待期间收到唤醒返回 {@code true}
   * @throws InterruptedException 等待线程被中断
   */
  boolean await(Duration timeout) throws InterruptedException;

  @Override
  void close();
}
