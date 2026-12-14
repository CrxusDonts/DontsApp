package com.donts.backend.blog.application;

import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.verifyNoInteractions;

import com.donts.backend.blog.domain.repository.PublishingRepository;
import com.donts.backend.blog.domain.share.DocumentShareRepository;
import com.donts.backend.knowledge.api.DocumentPermanentlyDeletedEvent;
import org.junit.jupiter.api.Test;
import org.mockito.InOrder;
import org.mockito.Mockito;

class BlogDocumentPurgeListenerTest {
  @Test
  void cleansShareRecordAndUnpublishedDraftInsideSameTransaction() {
    DocumentShareRepository shares = Mockito.mock(DocumentShareRepository.class);
    PublishingRepository publishing = Mockito.mock(PublishingRepository.class);
    BlogDocumentPurgeListener listener = new BlogDocumentPurgeListener(shares, publishing);

    listener.onDocumentPermanentlyDeleted(new DocumentPermanentlyDeletedEvent("alice", "doc-1"));

    InOrder order = inOrder(shares, publishing);
    order.verify(shares).lockOwner("alice");
    order.verify(shares).deleteByOwnerAndDocument("alice", "doc-1");
    order.verify(publishing).lockOwner("alice");
    order.verify(publishing).deleteUnpublishedBySource("alice", "doc-1");
  }

  @Test
  void ignoresIncompleteEvents() {
    DocumentShareRepository shares = Mockito.mock(DocumentShareRepository.class);
    PublishingRepository publishing = Mockito.mock(PublishingRepository.class);
    BlogDocumentPurgeListener listener = new BlogDocumentPurgeListener(shares, publishing);

    listener.onDocumentPermanentlyDeleted(null);
    listener.onDocumentPermanentlyDeleted(new DocumentPermanentlyDeletedEvent(null, "doc-1"));
    listener.onDocumentPermanentlyDeleted(new DocumentPermanentlyDeletedEvent("alice", null));

    verifyNoInteractions(shares, publishing);
  }
}
