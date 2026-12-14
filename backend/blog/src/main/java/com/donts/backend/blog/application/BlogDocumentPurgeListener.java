package com.donts.backend.blog.application;

import com.donts.backend.blog.domain.repository.PublishingRepository;
import com.donts.backend.blog.domain.share.DocumentShareRepository;
import com.donts.backend.knowledge.api.DocumentPermanentlyDeletedEvent;
import lombok.RequiredArgsConstructor;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;

/**
 * 监听回收站文档永久删除事件，在同一数据库事务内清理该文档的单篇分享记录与未发布博客草稿。
 */
@Component
@RequiredArgsConstructor
public class BlogDocumentPurgeListener {
  /** 单篇文章分享持久化端口。 */
  private final DocumentShareRepository shares;

  /** 博客发布文章持久化端口。 */
  private final PublishingRepository publishing;

  /**
   * 清理已永久删除文档的分享链接与未发布博客草稿；已发布或撤回的博客文章快照保持独立不变。
   *
   * @param event 回收站文档永久删除事件
   */
  @EventListener
  public void onDocumentPermanentlyDeleted(DocumentPermanentlyDeletedEvent event) {
    if (event == null || event.ownerId() == null || event.documentId() == null) {
      return;
    }
    shares.lockOwner(event.ownerId());
    shares.deleteByOwnerAndDocument(event.ownerId(), event.documentId());
    publishing.lockOwner(event.ownerId());
    publishing.deleteUnpublishedBySource(event.ownerId(), event.documentId());
  }
}
