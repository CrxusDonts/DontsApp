package com.donts.backend.agent.infrastructure.persistence.checkpoint;

import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.ThreadPage;
import io.agentscope.durable.SessionBackend;
import java.util.ArrayList;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 在业务会话锁内按框架公开目录取得本会话全部线程的存储键，避免按字符串前缀猜测归属。 */
@Component
@RequiredArgsConstructor
public class DurableSessionRecords {
  /** 与所有云端回合相同的 JDBC 后端。 */
  private final SessionBackend backend;

  public List<String> keys(String owner, String conversation) {
    SessionKey session = new SessionKey(owner, conversation);
    List<String> keys = new ArrayList<>();
    keys.add(session.storageKey());
    String cursor = null;
    try {
      do {
        ThreadPage page = backend.threads(session, cursor, 100);
        page.items().forEach(thread -> keys.add(thread.definition().key().storageKey()));
        cursor = page.cursor();
      } while (cursor != null);
    } catch (DurableException missing) {
      if (missing.code() != DurableException.Code.NOT_FOUND || cursor != null) {
        throw missing;
      }
      // 尚未开始任何回合的空会话没有框架记录。
      return List.of();
    }
    return List.copyOf(keys);
  }
}
