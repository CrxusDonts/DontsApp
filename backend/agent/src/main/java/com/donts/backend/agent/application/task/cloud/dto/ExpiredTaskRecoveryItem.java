package com.donts.backend.agent.application.task.cloud.dto;

import com.donts.backend.agent.application.conversation.cloud.dto.ConversationEventKind;

/**
 * 过期提案或租约恢复提交数据库终态后待推送的事件信息。
 *
 * @param ownerId   可信账号标识
 * @param view      更新后的任务公开视图
 * @param eventKind 事件类别（APPROVAL / TASK）
 * @param blocker   阻塞编码，可为空
 */
public record ExpiredTaskRecoveryItem(
    String ownerId, TaskView view, ConversationEventKind eventKind, String blocker) {}
