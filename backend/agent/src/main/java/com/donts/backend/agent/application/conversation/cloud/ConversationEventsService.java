package com.donts.backend.agent.application.conversation.cloud;

import com.donts.backend.agent.application.conversation.cloud.dto.AgentEventView;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationEventSubscription;
import com.donts.backend.agent.application.conversation.cloud.port.ConversationEventObserver;
import com.donts.backend.agent.application.conversation.cloud.port.ConversationStore;
import java.time.Duration;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

/**
 * 对话增量事件流读取与进程内唤醒订阅应用服务，隔离接口层与存储/观察者端口。
 */
@Service
@RequiredArgsConstructor
public class ConversationEventsService {
  /** 对话事件持久化查询端口。 */
  private final ConversationStore conversations;

  /** 对话级进程内增量事件观察者端口。 */
  private final ConversationEventObserver observer;

  /**
   * 按可信账号归属读取指定游标之后的增量事件。
   *
   * @param ownerId 可信账号标识
   * @param conversationId 对话标识
   * @param after 起始事件序号游标
   * @return 增量事件列表
   */
  public List<AgentEventView> events(String ownerId, String conversationId, long after) {
    return conversations.events(ownerId, conversationId, after);
  }

  /**
   * 注册指定对话的事件唤醒订阅句柄，由调用方负责关闭释放。
   *
   * @param conversationId 对话标识
   * @return 进程内观察订阅句柄
   */
  public ConversationEventSubscription subscribe(String conversationId) {
    ConversationEventObserver.Subscription subscription = observer.register(conversationId);
    return new ConversationEventSubscription() {
      @Override
      public boolean await(Duration timeout) throws InterruptedException {
        return subscription.await(timeout);
      }

      @Override
      public void close() {
        subscription.close();
      }
    };
  }
}
