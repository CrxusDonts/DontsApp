package com.donts.backend.agent.infrastructure.engine.durable.cloud;

import com.donts.backend.agent.infrastructure.engine.durable.DurableTurns;

/**
 * 原主任务的业务受理键，不携带任何正文、设备凭据或模型配置。
 *
 * @param taskId 产品任务标识
 * @param budgetEpoch 原预算周期
 * @param goalRevision 分工发起时的目标修订，普通主回合为零
 * @param wakeId 一组已结束分工的稳定唤醒号，普通主回合为空
 * @param wakeFrom 发起该组分工的主回合受理号，普通主回合为空
 */
record CloudTaskInput(
    String taskId, int budgetEpoch, long goalRevision, String wakeId, String wakeFrom)
    implements DurableTurns.Command {
  CloudTaskInput(String taskId, int budgetEpoch) {
    this(taskId, budgetEpoch, 0L, null, null);
  }

  @Override
  public String operationId() {
    return wakeId == null ? taskId + ":" + budgetEpoch : wakeId;
  }
}
