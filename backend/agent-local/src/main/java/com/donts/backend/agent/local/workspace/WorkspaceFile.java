package com.donts.backend.agent.local.workspace;

import com.donts.backend.common.digest.DigestUtils;
import java.nio.file.attribute.FileTime;

/**
 * 目录句柄下读取的普通文件版本。审批前后的比较同时覆盖原地修改与同名替换。
 *
 * @param key 文件系统标识
 * @param modified 最后修改时间
 * @param content 严格按 UTF-8 解码的原文
 */
record WorkspaceFile(Object key, FileTime modified, String content) {
  String digest() {
    return DigestUtils.sha256Hex(content);
  }

  String version() {
    return key + "/" + modified + "/" + digest();
  }

  @Override
  public String toString() {
    return "WorkspaceFile[modified=" + modified + "]";
  }
}
