package com.donts.backend.agent.application.task.port;

import com.donts.backend.agent.application.task.dto.RunLease;

/** 候选回答重试和撤回，具体传输与分页由宿主实现。 */
public interface AnswerControl {
  /**
   * 闭合先前未完成回答流并通知前端重新开始回答输出。
   *
   * @param lease 当前运行租约
   */
  void retryAnswer(RunLease lease);

  /** 撤回本轮仍打开的无效候选答复，并通知订阅者移除该消息。 */
  void discardAnswer(RunLease lease);
}
