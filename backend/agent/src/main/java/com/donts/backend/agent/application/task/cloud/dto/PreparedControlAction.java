package com.donts.backend.agent.application.task.cloud.dto;

import com.donts.backend.agent.domain.task.cloud.model.AgentTask;
import com.donts.backend.agent.domain.task.cloud.model.TaskTransition;

/**
 * 锁定会话并核对幂等记录后的控制动作准备结果。
 *
 * @param replayView     命中幂等重放时直接返回的任务视图，首次执行时为 null
 * @param aggregate      加锁重读后的任务聚合根
 * @param transition     领域聚合计算的合法状态迁移意图
 * @param conversationId 任务所属会话标识
 */
public record PreparedControlAction(
    TaskView replayView, AgentTask aggregate, TaskTransition transition, String conversationId) {}
