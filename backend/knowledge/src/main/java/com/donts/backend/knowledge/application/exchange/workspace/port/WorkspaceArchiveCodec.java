package com.donts.backend.knowledge.application.exchange.workspace.port;

import java.util.Map;

/**
 * 工作区导入导出归档编解码端口，隔离应用规划/导出编排与底层 ZIP 归档实现。
 */
public interface WorkspaceArchiveCodec {
  /**
   * 在受控条目数与解压字节预算内解包归档字节。
   *
   * @param bytes 原始归档字节
   * @return 相对路径到条目标签内容的映射（目录条目值为 {@code null}）
   */
  Map<String, byte[]> read(byte[] bytes);

  /**
   * 将相对路径条目集合编码为 ZIP 归档字节。
   *
   * @param entries 相对路径到条目标签内容的映射
   * @return 生成的归档字节
   */
  byte[] write(Map<String, byte[]> entries);
}
