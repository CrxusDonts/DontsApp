package com.donts.backend.agent.application.conversation.cloud.dto;

/**
 * 持久化层幂等分支冻结会话行后的结果（供应用层 {@code ConversationCoordinator} 协调模型配置继承）。
 *
 * @param conversation 创建或重放命中的新会话视图
 * @param newlyCreated 本次是否为首次分支写入
 */
public record ForkedConversation(ConversationView conversation, boolean newlyCreated) {}
