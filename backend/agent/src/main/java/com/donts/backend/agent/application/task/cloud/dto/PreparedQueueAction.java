package com.donts.backend.agent.application.task.cloud.dto;

import com.donts.backend.agent.domain.task.cloud.model.AgentTask;

/**
 * 排队任务撤回或补充动作锁定会话后的准备结果。
 *
 * @param replayView     命中幂等重放时直接返回的任务视图，首次执行时为 null
 * @param aggregate      加锁后的源排队任务聚合根
 * @param sourceGoal     源排队任务目标正文
 * @param conversationId 所属会话标识
 * @param actionKind     动作幂等记录类别（queue_apply / queue_withdraw）
 */
public record PreparedQueueAction(
    TaskView replayView,
    AgentTask aggregate,
    String sourceGoal,
    String conversationId,
    String actionKind) {}
