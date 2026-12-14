package com.donts.backend.capture.application.subscription;

import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Source;
import com.donts.backend.capture.application.subscription.port.SubscriptionCatalogStore;
import com.donts.backend.capture.application.subscription.port.SubscriptionEntryStore;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionEntryWrite;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionFeed;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionItem;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionRefresh;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionRefreshResult;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionSourceWrite;
import com.donts.backend.common.digest.DigestUtils;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.UUID;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/** 在短事务中提交来源和条目；调用方负责在事务外获取网络结果。 */
@Service
@RequiredArgsConstructor
public class SubscriptionIngestion {
  /** 首次订阅只将最新十篇设为未读。 */
  private static final int INITIAL_UNREAD_LIMIT = 10;

  /** 默认半小时更新，各来源之间错开最多五分钟。 */
  private static final Duration STANDARD_INTERVAL = Duration.ofMinutes(30);

  /** 抓取超时及短提交窗口结束后可由另一工作线程接手。 */
  private static final Duration LEASE_DURATION = Duration.ofMinutes(2);

  /** 退避最高为正常间隔的十六倍。 */
  private static final int MAX_BACKOFF_EXPONENT = 4;

  /** 容忍外站发布的轻微时钟偏移，超过该阈值时按发现时间排序。 */
  private static final Duration FUTURE_PUBLISHED_SKEW = Duration.ofMinutes(5);

  /** 来源元数据与租约。 */
  private final SubscriptionCatalogStore catalog;

  /** 新内容与已入库内容的原子合并。 */
  private final SubscriptionEntryStore entries;

  /** 让目录变更与刷新提交按账号串行。 */
  private final SubscriptionOwnership ownership;

  /** 时间基准可供隔离测试控制。 */
  private final Clock clock;

  @Transactional
  public Source addSource(String ownerId, String groupId, SubscriptionFeed feed) {
    return addSource(ownerId, groupId, feed, null, null);
  }

  @Transactional
  public Source addSource(
      String ownerId, String groupId, SubscriptionFeed feed, String etag, String lastModified) {
    ownership.lock(ownerId);
    ownership.requireGroup(ownerId, groupId);
    String feedKey = DigestUtils.sha256Hex(feed.feedUrl());
    Source existing = catalog.findByFeedKey(ownerId, feedKey);
    if (existing != null && existing.active()) {
      return existing;
    }
    boolean first = existing == null;
    String id = first ? UUID.randomUUID().toString() : existing.id();
    Instant now = clock.instant();
    SubscriptionSourceWrite source =
        SubscriptionSourceWrite.builder()
            .ownerId(ownerId)
            .id(id)
            .feedKey(feedKey)
            .feed(feed)
            .groupId(groupId)
            .etag(etag)
            .lastModified(lastModified)
            .now(now)
            .nextRefreshAt(nextRefreshAt(id, now, 0))
            .build();
    if (first) {
      catalog.insertSource(source);
    } else {
      catalog.reactivateSource(source);
    }
    merge(ownerId, id, feed, now);
    if (first && feed.items().size() > INITIAL_UNREAD_LIMIT) {
      entries.setInitialRead(ownerId, id, INITIAL_UNREAD_LIMIT);
    }
    return catalog.findSource(ownerId, id);
  }

  @Transactional
  public SubscriptionRefresh claim() {
    Instant now = clock.instant();
    return catalog.claimRefresh(UUID.randomUUID().toString(), now, now.plus(LEASE_DURATION));
  }

  @Transactional
  public void complete(SubscriptionRefresh refresh, SubscriptionFeed feed, String error) {
    complete(refresh, false, feed, null, null, error);
  }

  @Transactional
  public void complete(
      SubscriptionRefresh refresh,
      boolean notModified,
      SubscriptionFeed feed,
      String etag,
      String lastModified,
      String error) {
    ownership.lock(refresh.ownerId());
    Instant now = clock.instant();
    boolean succeeded = notModified || feed != null;
    int failures =
        succeeded ? 0 : Math.min(MAX_BACKOFF_EXPONENT, refresh.consecutiveFailures() + 1);
    SubscriptionRefreshResult result =
        SubscriptionRefreshResult.builder()
            .refresh(refresh)
            .notModified(notModified)
            .feed(feed)
            .etag(etag)
            .lastModified(lastModified)
            .now(now)
            .nextRefreshAt(nextRefreshAt(refresh.sourceId(), now, failures))
            .error(succeeded ? null : error)
            .consecutiveFailures(failures)
            .build();
    // 先校验并消耗当前租约。并发退订或已接手的旧请求不能写条目。
    if (catalog.finishRefresh(result) == 1 && !notModified && feed != null) {
      merge(refresh.ownerId(), refresh.sourceId(), feed, now);
    }
  }

  private void merge(String ownerId, String sourceId, SubscriptionFeed feed, Instant now) {
    List<SubscriptionEntryWrite> rows = new ArrayList<>();
    var keys = new HashSet<String>();
    for (SubscriptionItem item : feed.items()) {
      if (keys.add(item.key())) {
        Instant sortAt = resolveSortAt(item.publishedAt(), now);
        SubscriptionEntryWrite row =
            SubscriptionEntryWrite.builder()
                .id(UUID.randomUUID().toString())
                .item(item)
                .sortAt(sortAt)
                // 解析器保留同一时间条目的源内顺序，后续改稿不得改变这个顺序。
                .feedPriority(feed.items().size() - rows.size())
                .version(UUID.randomUUID().toString())
                .build();
        rows.add(row);
      }
    }
    if (!rows.isEmpty()) {
      entries.mergeEntries(ownerId, sourceId, now, rows);
    }
  }

  private static Instant resolveSortAt(Instant publishedAt, Instant now) {
    if (publishedAt == null || publishedAt.isAfter(now.plus(FUTURE_PUBLISHED_SKEW))) {
      return now;
    }
    return publishedAt;
  }

  private static Instant nextRefreshAt(String sourceId, Instant now, int failures) {
    int jitterSeconds = Math.floorMod(sourceId.hashCode(), 300);
    Duration interval = STANDARD_INTERVAL.multipliedBy(1L << failures).plusSeconds(jitterSeconds);
    return now.plus(interval);
  }
}
