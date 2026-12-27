package com.donts.backend.agent.local.workspace;

import com.donts.backend.agent.domain.approval.ApprovalState.Outcome;

/** 宿主负责单次确认、持久化决定与崩溃恢复。不得将相同工具的其他调用视为已确认。 */
@FunctionalInterface
public interface WorkspaceApproval {
  /** 仅在已记录本调用进入执行中后返回 true。未决定时可由 AgentScope 挂起。 */
  boolean confirm(WorkspaceRequest request) throws InterruptedException;

  /** 待审原调用的版本依据。没有这次调用的审批时，工具必须完成首次预检。 */
  default String basis(String callId, String tool, String path) {
    return null;
  }

  /**
   * @param exitCode 系统进程实际退出码，未取得时为空
   * @param code 执行器产生的固定错误码
   */
  record CommandReceipt(Integer exitCode, String code) {}

  /** 宿主按同一份审批记录执行结果，命令诊断不含命令原文、标准输出或错误输出。 */
  default void recordResult(WorkspaceRequest request, Outcome outcome, CommandReceipt command) {}

  /** 先让 NIO 有机会提交回执，再恢复线程的中断标记。丢失回执后只补记未知，保留已知诊断。 */
  default void settle(WorkspaceRequest request, Outcome outcome, CommandReceipt command) {
    boolean interrupted = Thread.interrupted();
    try {
      recordResult(request, outcome, command);
    } catch (RuntimeException unrecorded) {
      if (outcome != Outcome.UNKNOWN) {
        interrupted |= Thread.interrupted();
        recordResult(request, Outcome.UNKNOWN, command);
      }
      throw unrecorded;
    } finally {
      if (interrupted) {
        Thread.currentThread().interrupt();
      }
    }
  }
}
