package com.donts.backend.capture.application.subscription.port;

import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Entry;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionContent;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionCursor;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionEntryWrite;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionScope;
import java.time.Instant;
import java.util.List;

/** 条目分页、正文快照和订阅状态存储。 */
public interface SubscriptionEntryStore {
  List<Entry> list(String ownerId, SubscriptionScope scope, SubscriptionCursor cursor, int limit);

  Entry find(String ownerId, String id);

  SubscriptionContent findContent(String ownerId, String id);

  SubscriptionContent lockContent(String ownerId, String id);

  int patchState(String ownerId, String id, Boolean read, Boolean starred);

  void storeExtraction(String ownerId, String id, String version, String markdown);

  void associateCapture(String ownerId, String id, String captureId);

  void setInitialRead(String ownerId, String sourceId, int unreadLimit);

  void mergeEntries(
      String ownerId, String sourceId, Instant now, List<SubscriptionEntryWrite> rows);
}
