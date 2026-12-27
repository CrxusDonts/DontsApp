package com.donts.backend.agent.application.task.cloud.dto;

/**
 * 首轮任务成功完成后发布的应用事件，用于在事务提交后触发会话标题异步生成。
 *
 * @param ownerId        可信账号标识
 * @param conversationId 会话标识
 * @param taskId         已完成的任务标识
 * @param goal           用户本轮目标文本
 * @param answer         助手最终答复摘要
 */
public record TaskCompletedForTitleEvent(
    String ownerId, String conversationId, String taskId, String goal, String answer) {}
