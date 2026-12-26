package com.donts.backend.desktop.workspace;

/** 宿主负责单次确认、持久化决定与崩溃恢复。不得将相同工具的其他调用视为已确认。 */
@FunctionalInterface
public interface WorkspaceApproval {
  /** 仅在已记录本调用进入执行中后返回 true。等待确认期间须响应中断。 */
  boolean confirm(WorkspaceRequest request) throws InterruptedException;

  /** 已确认操作的结果明确，包括审批后检测到冲突或命令非零退出。 */
  default void completed(WorkspaceRequest request) {}

  /** 已知成功或已知失败，命令仅在退出码为零时成功。 */
  default void completed(WorkspaceRequest request, boolean success) {
    completed(request);
  }

  /** 仅传递执行器生成的结构化诊断，不保存命令、标准输出和错误输出。 */
  default void completed(WorkspaceRequest request, boolean success, CommandReceipt command) {
    completed(request, success);
  }

  /**
   * @param failedStage 失败的管道段号，从 1 开始
   * @param exitCode 系统进程实际退出码，未取得时为空
   * @param code 执行器产生的固定错误码
   */
  record CommandReceipt(Integer failedStage, Integer exitCode, String code) {}

  /** 操作可能已部分生效。宿主应阻止自动重放，等待人工核实。 */
  default void unknown(WorkspaceRequest request) {}

  /** 已知的中断原因独立于副作用是否生效，不得据此将操作当作可重试的失败。 */
  default void unknown(WorkspaceRequest request, CommandReceipt command) {
    unknown(request);
  }
}
