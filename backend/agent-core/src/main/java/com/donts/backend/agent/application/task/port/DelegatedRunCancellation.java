package com.donts.backend.agent.application.task.port;

/**
 * 在用户停止意图提交后通知对应的持久化后台执行。
 */
public interface DelegatedRunCancellation {
  /**
   * 向指定分工的官方 Job 发出取消命令；尚未被领取的工作由启动前权限检查拦截。
   *
   * @param childId 派生子任务 UUID 标识
   */
  void cancel(String childId);
}
