package com.donts.backend.agent.application.task.cloud.dto;

import java.time.Instant;
import lombok.Builder;

/**
 * 框架已持有的会话执行权在任务事务中的投影，禁止业务侧自行续租。
 *
 * @param ownerId 可信账号标识
 * @param conversationId 排队所属会话
 * @param taskId 待执行任务
 * @param budgetEpoch 显式恢复时更新的预算周期
 * @param epoch 框架在同一会话线程中递增的租约代次
 * @param expiresAt 框架数据库时钟给出的有效期限
 * @param wakeId 后台结果组的稳定标识，普通主回合为空
 * @param wakeGoalRevision 发起后台分工时的目标修订
 * @param runId 本次执行的唯一标识
 */
@Builder
public record TaskRunBinding(
    String ownerId,
    String conversationId,
    String taskId,
    int budgetEpoch,
    long epoch,
    Instant expiresAt,
    String wakeId,
    long wakeGoalRevision,
    String runId) {}
