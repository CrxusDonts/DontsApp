package com.donts.backend.agent.infrastructure.engine.durable;

import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Result;

/**
 * 主线程只接受通过业务准入的任务或其后台分工的脱敏完成回执，不携带设备凭据或模型配置。
 *
 * @param taskId 产品任务唯一标识
 * @param budgetEpoch 准入时的预算周期
 * @param goalRevision 后台汇报仅允许回到产生它的目标修订
 * @param report 后台汇报，普通任务为空
 */
record CloudTaskInput(String taskId, int budgetEpoch, long goalRevision, Result report) {
  CloudTaskInput(String taskId, int budgetEpoch) {
    this(taskId, budgetEpoch, 0L, null);
  }
}
