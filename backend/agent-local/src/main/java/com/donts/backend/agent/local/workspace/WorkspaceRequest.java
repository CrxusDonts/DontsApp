package com.donts.backend.agent.local.workspace;

import lombok.Builder;

/**
 * 本次操作的不可变审批预览。文件正文和命令不得写入日志。
 *
 * @param callId 本轮工具调用标识
 * @param tool 工具名
 * @param path 工作区内相对路径，命令在根目录 . 运行
 * @param preview 展示给用户的完整变更或命令及权限说明
 * @param digest 绑定工作区、操作参数与目标版本的 SHA-256 摘要
 * @param basis 仅供恢复时比对的文件版本或已冻结工具定义的摘要
 * @param shellAccess 仅命令审批具有互斥的沙箱权限，其他工具为空
 */
@Builder
public record WorkspaceRequest(
    String callId,
    String tool,
    String path,
    String preview,
    String digest,
    String basis,
    ShellAccess shellAccess) {
  @Override
  public String toString() {
    return "WorkspaceRequest[tool=" + tool + ", digest=" + digest + "]";
  }
}
