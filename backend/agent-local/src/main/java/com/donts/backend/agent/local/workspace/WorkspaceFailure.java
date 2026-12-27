package com.donts.backend.agent.local.workspace;

import java.io.IOException;
import lombok.Getter;

/** 仅携带可返回模型的工作区错误。底层路径、命令及原始系统异常均不外传。 */
@Getter
final class WorkspaceFailure extends IOException {
  /** 操作没有取得权限，或指定的安全执行环境不可用。 */
  static final String DENIED = "denied";

  /** 操作未生效或执行明确失败。 */
  static final String ERROR = "error";

  /** 工具执行状态，区分拒绝、已知失败与结果未知。 */
  private final String status;

  /** 可用于判断下一步处理方式的稳定错误码。 */
  private final String code;

  WorkspaceFailure(String status, String code, String message) {
    super(message);
    this.status = status;
    this.code = code;
  }

  /** 不能证明操作结果时，宿主必须阻止自动重放。 */
  static final String UNKNOWN = "unknown";

  static WorkspaceFailure unknown() {
    return new WorkspaceFailure(UNKNOWN, "outcome_unknown", "结果未知，可能已有部分变更。请先核实工作区，禁止自动重试。");
  }

  static WorkspaceFailure denied() {
    return new WorkspaceFailure(DENIED, "path_denied", "只能访问授权目录中的普通文件或目录，不能访问链接、隐藏文件或敏感路径。");
  }

  static WorkspaceFailure changed() {
    return new WorkspaceFailure(ERROR, "workspace_changed", "工作区、目录或文件已经改变，请重新读取并核对。");
  }

  static WorkspaceFailure invalidText() {
    return new WorkspaceFailure(ERROR, "invalid_text", "仅支持不超过 1 MiB、无 NUL 字符的 UTF-8 文本文件。");
  }
}
