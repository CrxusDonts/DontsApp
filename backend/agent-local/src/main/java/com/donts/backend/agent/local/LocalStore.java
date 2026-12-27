package com.donts.backend.agent.local;

import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.agent.local.Conversation.Turn;
import java.io.IOException;
import java.nio.file.Path;
import java.util.List;
import java.util.Map;
import java.util.Optional;

/** 账号业务库的会话端口。授权和执行检查点各有独立的业务与框架所有者。 */
interface LocalStore extends AutoCloseable {
  LocalDatabase database();

  default Path directory() {
    return database().getDirectory();
  }

  List<Map<String, Object>> list();

  /** 只加载最新一页和所有尚需接续的分工。 */
  Optional<Conversation> load(String id);

  /** @param input 原先受理的输入
   * @param taskId 原任务标识
   * @param waking 是否为后台接续
   */
  record Admission(Conversation.Input input, String taskId, boolean waking) {}

  Optional<Admission> admission(String id, String operation);

  List<Turn> earlier(String id, String beforeOperation);

  HistoryWindow history(String id, String operation);

  default Conversation require(String id) {
    return load(id).orElseThrow(() -> new LocalFailure("not_found"));
  }

  /** 仅接纳首次创建的会话，永不覆盖同名数据。 */
  void admit(Conversation conversation);

  /** 在旧修订之上原子记录变更，可绑定一次本机记忆更新。 */
  void save(
      Conversation previous,
      Conversation next,
      Turn replacement,
      LocalDatabase.Work<Void> mutation);

  void delete(String id);

  @Override
  void close() throws IOException;
}
