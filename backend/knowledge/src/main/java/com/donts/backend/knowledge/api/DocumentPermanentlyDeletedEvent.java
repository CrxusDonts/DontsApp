package com.donts.backend.knowledge.api;

/**
 * 回收站文档永久删除时在同事务内发布的公开领域事件，供下游模块清理附属引用。
 *
 * @param ownerId 可信归属账号标识
 * @param documentId 已永久删除的文档标识
 */
public record DocumentPermanentlyDeletedEvent(String ownerId, String documentId) {}
