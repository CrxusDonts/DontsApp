package com.donts.backend.capture.application.subscription.port;

import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Group;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Source;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionRefresh;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionRefreshResult;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionSourceWrite;
import java.time.Instant;
import java.util.List;

/** 分组、来源和刷新租约读写。 */
public interface SubscriptionCatalogStore {
  List<Group> listGroups(String ownerId);

  List<Source> listSources(String ownerId);

  boolean hasGroup(String ownerId, String id);

  boolean hasSource(String ownerId, String id);

  Source findSource(String ownerId, String id);

  Source findByFeedKey(String ownerId, String feedKey);

  void insertGroup(String ownerId, String id, String name);

  int renameGroup(String ownerId, String id, String name);

  int deleteGroup(String ownerId, String id);

  void ungroupSources(String ownerId, String groupId);

  void insertSource(SubscriptionSourceWrite source);

  void reactivateSource(SubscriptionSourceWrite source);

  int moveSource(String ownerId, String id, String groupId);

  int renameSource(String ownerId, String id, String customTitle);

  int setSourceActive(String ownerId, String id, boolean active, Instant now);

  void deleteSourceBatchItems(String ownerId, String sourceId);

  void deleteSourceEntries(String ownerId, String sourceId);

  int deleteSource(String ownerId, String id);

  int requestRefresh(String ownerId, String sourceId, Instant now);

  SubscriptionRefresh claimRefresh(String token, Instant now, Instant leaseUntil);

  int finishRefresh(SubscriptionRefreshResult result);
}
