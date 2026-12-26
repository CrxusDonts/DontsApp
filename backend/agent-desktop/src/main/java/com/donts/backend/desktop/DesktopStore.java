package com.donts.backend.desktop;

import java.io.IOException;
import java.nio.file.Path;
import java.util.List;
import java.util.Map;
import java.util.Optional;

/** 本机持久化边界。一次提交覆盖该轮正文、操作号、审批结果和用量，宿主仅在成功后确认接纳。 */
interface DesktopStore extends AutoCloseable {
  /** 不允许项目工具读取存储目录及其上级目录。 */
  Path directory();

  List<Map<String, Object>> list();

  Optional<Conversation> load(String id);

  default Conversation require(String id) {
    return load(id).orElseThrow(() -> new DesktopFailure("not_found"));
  }

  /** 在首个模型请求之前保留本轮的操作号和足够的回执空间。 */
  void admit(Conversation conversation);

  void save(Conversation conversation);

  void delete(String id);

  @Override
  void close() throws IOException;
}
