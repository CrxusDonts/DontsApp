package com.donts.backend.agent.application.conversation.cloud.dto;

/**
 * 持久化层幂等创建或重放会话行后的结果（供应用层 {@code ConversationCoordinator} 协调会话模型初始化）。
 *
 * @param conversation 创建或重放命中的会话视图
 * @param newlyCreated 本次是否为首次插入行
 */
public record CreatedConversation(ConversationView conversation, boolean newlyCreated) {}
