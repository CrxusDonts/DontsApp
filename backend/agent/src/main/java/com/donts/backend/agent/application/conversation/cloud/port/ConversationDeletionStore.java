package com.donts.backend.agent.application.conversation.cloud.port;

/** 校验会话空闲状态并在单事务内级联清理单条会话及其附属记录的持久化端口。 */
public interface ConversationDeletionStore {
  /**
   * 锁住并删除归属会话及其任务、消息、事件、产物、检查点、授权与定时任务； 若会话不存在或外归属抛出 NOT_FOUND，存在运行中或待处理任务抛出
   * AGENT_CONVERSATION_BUSY。
   *
   * @param ownerId 可信所属账号标识
   * @param conversationId 会话标识
   */
  void deleteConversation(String ownerId, String conversationId);
}
