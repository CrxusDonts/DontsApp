package com.donts.backend.capture.application.subscription;

import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Candidate;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Count;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Discovery;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Group;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Overview;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Source;
import com.donts.backend.capture.application.subscription.port.SubscriptionCatalogStore;
import com.donts.backend.capture.application.subscription.port.SubscriptionReader;
import com.donts.backend.capture.application.subscription.port.SubscriptionRefreshSignal;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionFeed;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionItem;
import com.donts.backend.capture.domain.model.CaptureValidation;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.validation.UuidValidator;
import java.time.Clock;
import java.util.List;
import java.util.UUID;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;

/** 订阅目录、预览、来源管理与手动刷新入口。 */
@Service
@RequiredArgsConstructor
public class SubscriptionCatalogService {
  /** 每个发现候选返回的近期标题上限。 */
  private static final int DISCOVERY_TITLE_LIMIT = 5;

  /** 分组名称最大码点数。 */
  private static final int GROUP_NAME_LIMIT = 100;

  /** 自定义来源名称最大码点数。 */
  private static final int SOURCE_TITLE_LIMIT = 200;

  /** 订阅目录持久化。 */
  private final SubscriptionCatalogStore catalog;

  /** 在组内短事务中合并首次或恢复订阅的内容。 */
  private final SubscriptionIngestion ingestion;

  /** 受控发现与抓取放在事务外。 */
  private final SubscriptionReader reader;

  /** 账号与资源归属。 */
  private final SubscriptionOwnership ownership;

  /** 手动刷新提交后的本机唤醒。 */
  private final SubscriptionRefreshSignal signal;

  /** 调度时间来源。 */
  private final Clock clock;

  @Transactional(readOnly = true, isolation = Isolation.REPEATABLE_READ)
  public Overview overview(String ownerId) {
    return new Overview(catalog.listGroups(ownerId), catalog.listSources(ownerId));
  }

  public Discovery discover(String ownerId, String url) {
    String normalized = SubscriptionFeed.normalizeUserUrl(url);
    List<SubscriptionFeed> feeds = reader.discover(ownerId, normalized);
    List<Candidate> candidates =
        feeds.stream()
            .map(
                feed -> {
                  List<String> titles =
                      feed.items().stream()
                          .map(SubscriptionItem::title)
                          .limit(DISCOVERY_TITLE_LIMIT)
                          .toList();
                  return new Candidate(feed.title(), feed.feedUrl(), feed.siteUrl(), titles);
                })
            .toList();
    return new Discovery(candidates);
  }

  public Source createSource(String ownerId, String feedUrl, String groupId) {
    String normalized = SubscriptionFeed.normalizeUserUrl(feedUrl);
    String validGroupId = optionalId(groupId);
    ownership.requireGroup(ownerId, validGroupId);
    Source existing = catalog.findByFeedKey(ownerId, DigestUtils.sha256Hex(normalized));
    if (existing != null && existing.active()) {
      return existing;
    }
    // 已退订和新来源都重新验证，网络返回后再在事务内去重和写入条目。
    SubscriptionReader.ConditionalFetch fetched = reader.fetch(ownerId, normalized, null, null);
    if (fetched != null && fetched.feed() != null) {
      return ingestion.addSource(
          ownerId, validGroupId, fetched.feed(), fetched.etag(), fetched.lastModified());
    }
    SubscriptionFeed feed = reader.fetch(ownerId, normalized);
    return ingestion.addSource(ownerId, validGroupId, feed);
  }

  @Transactional
  public Source moveSource(String ownerId, String id, String groupId) {
    String sourceId = UuidValidator.requireCanonical(id);
    String validGroupId = optionalId(groupId);
    ownership.lock(ownerId);
    ownership.requireGroup(ownerId, validGroupId);
    if (catalog.moveSource(ownerId, sourceId, validGroupId) == 0) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    return catalog.findSource(ownerId, sourceId);
  }

  @Transactional
  public Source renameSource(String ownerId, String id, String title) {
    String sourceId = UuidValidator.requireCanonical(id);
    String customTitle =
        title == null || title.isBlank()
            ? null
            : CaptureValidation.requiredBody(title, SOURCE_TITLE_LIMIT);
    ownership.lock(ownerId);
    if (catalog.renameSource(ownerId, sourceId, customTitle) == 0) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    return catalog.findSource(ownerId, sourceId);
  }

  @Transactional
  public void deleteSource(String ownerId, String id) {
    String sourceId = UuidValidator.requireCanonical(id);
    ownership.lock(ownerId);
    if (!catalog.hasSource(ownerId, sourceId)) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    catalog.deleteSourceBatchItems(ownerId, sourceId);
    catalog.deleteSourceEntries(ownerId, sourceId);
    if (catalog.deleteSource(ownerId, sourceId) == 0) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
  }

  @Transactional
  public Source setSourceActive(String ownerId, String id, boolean active) {
    String sourceId = UuidValidator.requireCanonical(id);
    ownership.lock(ownerId);
    if (catalog.setSourceActive(ownerId, sourceId, active, clock.instant()) == 0) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    Source result = catalog.findSource(ownerId, sourceId);
    if (result.refreshing()) {
      signal.afterCommit();
    }
    return result;
  }

  @Transactional
  public Group createGroup(String ownerId, String name) {
    String validName = CaptureValidation.requiredBody(name, GROUP_NAME_LIMIT);
    String id = UUID.randomUUID().toString();
    ownership.lock(ownerId);
    catalog.insertGroup(ownerId, id, validName);
    return new Group(id, validName);
  }

  @Transactional
  public Group renameGroup(String ownerId, String id, String name) {
    String groupId = UuidValidator.requireCanonical(id);
    String validName = CaptureValidation.requiredBody(name, GROUP_NAME_LIMIT);
    ownership.lock(ownerId);
    if (catalog.renameGroup(ownerId, groupId, validName) == 0) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    return new Group(groupId, validName);
  }

  @Transactional
  public void deleteGroup(String ownerId, String id) {
    String groupId = UuidValidator.requireCanonical(id);
    ownership.lock(ownerId);
    if (catalog.deleteGroup(ownerId, groupId) == 0) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    catalog.ungroupSources(ownerId, groupId);
  }

  @Transactional
  public Count requestRefresh(String ownerId, String sourceId) {
    String validSourceId = optionalId(sourceId);
    ownership.lock(ownerId);
    ownership.requireSource(ownerId, validSourceId);
    int count = catalog.requestRefresh(ownerId, validSourceId, clock.instant());
    if (count > 0) {
      signal.afterCommit();
    }
    return new Count(count);
  }

  private static String optionalId(String id) {
    return id == null ? null : UuidValidator.requireCanonical(id);
  }
}
