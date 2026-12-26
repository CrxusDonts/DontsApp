package com.donts.backend.agent.infrastructure.persistence.task;

import lombok.Builder;

/**
 * 已提交的业务任务与框架回合之间需要同步的最小信息。
 *
 * @param id 任务标识
 * @param ownerId 所属账号
 * @param conversationId 所属会话
 * @param budgetEpoch 显式恢复后形成新回合
 * @param goalRevision 排队修改或运行引导产生的目标修订
 * @param fence 当前业务运行代次
 * @param status 已提交的任务状态
 * @param wakeId 当前由后台结果触发的主回合标识
 * @param superseded 是否已被替换
 */
@Builder
public record TaskHandoffRow(
    String id,
    String ownerId,
    String conversationId,
    int budgetEpoch,
    long goalRevision,
    long fence,
    String status,
    String wakeId,
    boolean superseded) {}
