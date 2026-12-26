package com.donts.backend.desktop;

import java.io.IOException;
import java.nio.file.Path;
import java.util.List;
import java.util.Map;
import java.util.Optional;

/** 账号业务库的会话端口。授权和执行检查点各有独立的业务与框架所有者。 */
interface DesktopStore extends AutoCloseable {
  DesktopDatabase database();

  default Path directory() {
    return database().getDirectory();
  }

  List<Map<String, Object>> list();

  Optional<Conversation> load(String id);

  default Conversation require(String id) {
    return load(id).orElseThrow(() -> new DesktopFailure("not_found"));
  }

  /** 仅接纳首次创建的会话，永不覆盖同名数据。 */
  void admit(Conversation conversation);

  /** 在旧修订之上原子记录变更，可绑定一次本机记忆更新。 */
  void save(Conversation previous, Conversation next, DesktopDatabase.Work<Void> mutation);

  void delete(String id);

  @Override
  void close() throws IOException;
}
