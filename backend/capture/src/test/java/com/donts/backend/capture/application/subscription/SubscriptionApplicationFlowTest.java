package com.donts.backend.capture.application.subscription;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Group;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.OpmlExport;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.OpmlImportResult;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Source;
import com.donts.backend.capture.application.subscription.port.SubscriptionBatchStore;
import com.donts.backend.capture.application.subscription.port.SubscriptionCatalogStore;
import com.donts.backend.capture.application.subscription.port.SubscriptionEntryStore;
import com.donts.backend.capture.application.subscription.port.SubscriptionReader;
import com.donts.backend.capture.application.subscription.port.SubscriptionReader.ConditionalFetch;
import com.donts.backend.capture.application.subscription.port.SubscriptionRefreshSignal;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionEntryWrite;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionFeed;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionItem;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionRefresh;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionRefreshResult;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionScope;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.OwnerLockApi;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.List;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

class SubscriptionApplicationFlowTest {
  private static final Instant NOW = Instant.parse("2026-12-14T10:00:00Z");
  private static final String OWNER = "00000000-0000-4000-8000-000000000099";
  private static final String SOURCE = "00000000-0000-4000-8000-000000000001";

  @Test
  void clampsFuturePublishedAtBeyondFiveMinutesToNow() {
    SubscriptionCatalogStore catalog = mock(SubscriptionCatalogStore.class);
    SubscriptionEntryStore entries = mock(SubscriptionEntryStore.class);
    OwnerLockApi locks = mock(OwnerLockApi.class);
    when(locks.lockOwner("capture.subscription", OWNER)).thenReturn(true);
    when(catalog.finishRefresh(any())).thenReturn(1);

    Clock clock = Clock.fixed(NOW, ZoneOffset.UTC);
    SubscriptionIngestion ingestion =
        new SubscriptionIngestion(
            catalog, entries, new SubscriptionOwnership(locks, catalog), clock);

    SubscriptionItem future =
        SubscriptionItem.builder()
            .key("future")
            .title("错年份文章")
            .publishedAt(NOW.plus(Duration.ofMinutes(10)))
            .contentKind("body")
            .markdown("正文")
            .preview("正文")
            .build();
    SubscriptionItem slightSkew =
        SubscriptionItem.builder()
            .key("skew")
            .title("轻微偏移")
            .publishedAt(NOW.plus(Duration.ofMinutes(4)))
            .contentKind("body")
            .markdown("正文")
            .preview("正文")
            .build();
    SubscriptionFeed feed =
        new SubscriptionFeed("源", "https://example.org/rss.xml", null, List.of(future, slightSkew));
    SubscriptionRefresh refresh =
        new SubscriptionRefresh(OWNER, SOURCE, "https://example.org/rss.xml", "tok", 0);

    ingestion.complete(refresh, feed, null);

    @SuppressWarnings("unchecked")
    ArgumentCaptor<List<SubscriptionEntryWrite>> rowsCaptor = ArgumentCaptor.forClass(List.class);
    verify(entries).mergeEntries(eq(OWNER), eq(SOURCE), eq(NOW), rowsCaptor.capture());
    List<SubscriptionEntryWrite> rows = rowsCaptor.getValue();
    assertThat(rows).hasSize(2);
    assertThat(rows.get(0).sortAt()).isEqualTo(NOW);
    assertThat(rows.get(1).sortAt()).isEqualTo(NOW.plus(Duration.ofMinutes(4)));
  }

  @Test
  void refreshHandlesNotModifiedSuccessFailureAndThrottlesPurgeExpired() {
    SubscriptionCatalogStore catalog = mock(SubscriptionCatalogStore.class);
    SubscriptionEntryStore entries = mock(SubscriptionEntryStore.class);
    SubscriptionBatchStore batchStore = mock(SubscriptionBatchStore.class);
    SubscriptionReader reader = mock(SubscriptionReader.class);
    OwnerLockApi locks = mock(OwnerLockApi.class);
    when(locks.lockOwner("capture.subscription", OWNER)).thenReturn(true);
    when(catalog.finishRefresh(any())).thenReturn(1);

    AtomicReference<Instant> currentTime = new AtomicReference<>(NOW);
    Clock clock =
        new Clock() {
          @Override
          public ZoneId getZone() {
            return ZoneOffset.UTC;
          }

          @Override
          public Clock withZone(ZoneId zone) {
            return this;
          }

          @Override
          public Instant instant() {
            return currentTime.get();
          }
        };
    SubscriptionOwnership ownership = new SubscriptionOwnership(locks, catalog);
    SubscriptionIngestion ingestion = new SubscriptionIngestion(catalog, entries, ownership, clock);
    SubscriptionReadBatches batches = new SubscriptionReadBatches(batchStore, ownership, clock);
    SubscriptionRefreshService service =
        new SubscriptionRefreshService(ingestion, batches, reader, clock);

    // 1. 空闲轮询每 10 分钟最多执行一次 purgeExpired。
    when(catalog.claimRefresh(any(), any(), any())).thenReturn(null);
    assertThat(service.runOne(() -> {})).isFalse();
    assertThat(service.runOne(() -> {})).isFalse();
    currentTime.set(NOW.plus(Duration.ofMinutes(9)));
    assertThat(service.runOne(() -> {})).isFalse();
    verify(batchStore, times(1)).purgeExpired(any());

    currentTime.set(NOW.plus(Duration.ofMinutes(10)));
    assertThat(service.runOne(() -> {})).isFalse();
    verify(batchStore, times(2)).purgeExpired(any());

    // 2. 304 Not Modified 更新成功状态、不解析/合并条目并透传新旧验证头。
    SubscriptionRefresh claimed304 =
        SubscriptionRefresh.builder()
            .ownerId(OWNER)
            .sourceId(SOURCE)
            .feedUrl("https://example.org/rss.xml")
            .token("tok-1")
            .consecutiveFailures(2)
            .etag("\"v1\"")
            .lastModified("Sun, 13 Dec 2026 08:00:00 GMT")
            .build();
    when(catalog.claimRefresh(any(), any(), any())).thenReturn(claimed304);
    when(reader.fetch(
            OWNER, "https://example.org/rss.xml", "\"v1\"", "Sun, 13 Dec 2026 08:00:00 GMT"))
        .thenReturn(new ConditionalFetch(true, null, "\"v2\"", null));

    assertThat(service.runOne(() -> {})).isTrue();
    verify(entries, never()).mergeEntries(any(), any(), any(), any());
    ArgumentCaptor<SubscriptionRefreshResult> resultCaptor =
        ArgumentCaptor.forClass(SubscriptionRefreshResult.class);
    verify(catalog, times(1)).finishRefresh(resultCaptor.capture());
    SubscriptionRefreshResult res304 = resultCaptor.getValue();
    assertThat(res304.notModified()).isTrue();
    assertThat(res304.feed()).isNull();
    assertThat(res304.etag()).isEqualTo("\"v2\"");
    assertThat(res304.error()).isNull();
    assertThat(res304.consecutiveFailures()).isZero();

    // 3. 200 OK 保存新 etag/lastModified 并合并条目；失败递增 consecutiveFailures。
    SubscriptionFeed updatedFeed =
        new SubscriptionFeed("新标题", "https://example.org/rss.xml", null, List.of());
    when(reader.fetch(
            OWNER, "https://example.org/rss.xml", "\"v1\"", "Sun, 13 Dec 2026 08:00:00 GMT"))
        .thenReturn(
            new ConditionalFetch(false, updatedFeed, "\"v3\"", "Mon, 14 Dec 2026 10:00:00 GMT"))
        .thenThrow(new BusinessException(ErrorCode.SUBSCRIPTION_FETCH_FAILED));

    assertThat(service.runOne(() -> {})).isTrue();
    assertThat(service.runOne(() -> {})).isTrue();

    verify(catalog, times(3)).finishRefresh(resultCaptor.capture());
    List<SubscriptionRefreshResult> results = resultCaptor.getAllValues();
    SubscriptionRefreshResult res200 = results.get(results.size() - 2);
    assertThat(res200.notModified()).isFalse();
    assertThat(res200.feed()).isEqualTo(updatedFeed);
    assertThat(res200.etag()).isEqualTo("\"v3\"");
    assertThat(res200.lastModified()).isEqualTo("Mon, 14 Dec 2026 10:00:00 GMT");
    assertThat(res200.consecutiveFailures()).isZero();

    SubscriptionRefreshResult resFail = results.getLast();
    assertThat(resFail.notModified()).isFalse();
    assertThat(resFail.feed()).isNull();
    assertThat(resFail.error()).isNotBlank();
    assertThat(resFail.consecutiveFailures()).isEqualTo(3);
  }

  @Test
  void supportsSearchScopeRenameDeleteSourceAndOpmlRoundTrip() {
    SubscriptionScope scope = new SubscriptionScope("unread", null, null, false, "100%_test\\a");
    assertThat(scope.queryLikePattern()).isEqualTo("%100\\%\\_test\\\\a%");
    // Verify exact LIKE escaping via SqlPatterns
    assertThat(new SubscriptionScope("all", null, null, false, "  ").query()).isNull();

    SubscriptionCatalogStore catalog = mock(SubscriptionCatalogStore.class);
    SubscriptionEntryStore entries = mock(SubscriptionEntryStore.class);
    SubscriptionReader reader = mock(SubscriptionReader.class);
    SubscriptionRefreshSignal signal = mock(SubscriptionRefreshSignal.class);
    OwnerLockApi locks = mock(OwnerLockApi.class);
    when(locks.lockOwner("capture.subscription", OWNER)).thenReturn(true);
    when(catalog.hasSource(OWNER, SOURCE)).thenReturn(true);
    when(catalog.deleteSource(OWNER, SOURCE)).thenReturn(1);
    when(catalog.renameSource(OWNER, SOURCE, "自定义源名")).thenReturn(1);
    Source renamed =
        Source.builder()
            .id(SOURCE)
            .title("自定义源名")
            .feedUrl("https://example.org/rss.xml")
            .siteUrl("https://example.org")
            .groupId("g1")
            .active(true)
            .unreadCount(2)
            .refreshing(false)
            .build();
    when(catalog.findSource(OWNER, SOURCE)).thenReturn(renamed);

    Clock clock = Clock.fixed(NOW, ZoneOffset.UTC);
    SubscriptionOwnership ownership = new SubscriptionOwnership(locks, catalog);
    SubscriptionIngestion ingestion = new SubscriptionIngestion(catalog, entries, ownership, clock);
    SubscriptionCatalogService catalogService =
        new SubscriptionCatalogService(catalog, ingestion, reader, ownership, signal, clock);

    assertThat(catalogService.renameSource(OWNER, SOURCE, " 自定义源名 ").title()).isEqualTo("自定义源名");
    catalogService.deleteSource(OWNER, SOURCE);
    verify(catalog).deleteSourceBatchItems(OWNER, SOURCE);
    verify(catalog).deleteSourceEntries(OWNER, SOURCE);
    verify(catalog).deleteSource(OWNER, SOURCE);

    when(catalog.listGroups(OWNER)).thenReturn(List.of(new Group("g1", "工程 & <技术>")));
    when(catalog.hasGroup(OWNER, "g1")).thenReturn(true);
    when(catalog.listSources(OWNER)).thenReturn(List.of(renamed));
    SubscriptionOpmlService opmlService =
        new SubscriptionOpmlService(catalog, catalogService, ingestion, reader);
    OpmlExport exported = opmlService.exportOpml(OWNER);
    assertThat(exported.sourceCount()).isEqualTo(1);
    assertThat(exported.opmlXml())
        .contains("工程 &amp; &lt;技术&gt;", "https://example.org/rss.xml", "自定义源名");

    String newFeedUrl = "https://new.example.org/feed.xml";
    String existingKey = DigestUtils.sha256Hex("https://example.org/rss.xml");
    when(catalog.findByFeedKey(OWNER, existingKey)).thenReturn(renamed);
    when(catalog.findByFeedKey(OWNER, DigestUtils.sha256Hex(newFeedUrl))).thenReturn(null);
    SubscriptionFeed fetchedNew =
        new SubscriptionFeed("新博客", newFeedUrl, "https://new.example.org", List.of());
    when(reader.fetch(OWNER, newFeedUrl, null, null))
        .thenReturn(new ConditionalFetch(false, fetchedNew, null, null));
    when(reader.fetch(OWNER, "https://bad.example.org/feed.xml", null, null))
        .thenThrow(new BusinessException(ErrorCode.SUBSCRIPTION_FETCH_FAILED));

    String importXml =
        """
        <opml version="2.0">
          <body>
            <outline text="工程 &amp; &lt;技术&gt;">
              <outline type="rss" text="已有" xmlUrl="https://example.org/rss.xml"/>
              <outline type="rss" text="新博客" xmlUrl="https://new.example.org/feed.xml"/>
              <outline type="rss" text="失败源" xmlUrl="https://bad.example.org/feed.xml"/>
            </outline>
          </body>
        </opml>
        """;
    OpmlImportResult imported = opmlService.importOpml(OWNER, importXml);
    assertThat(imported.total()).isEqualTo(3);
    assertThat(imported.added()).isEqualTo(1);
    assertThat(imported.skipped()).isEqualTo(1);
    assertThat(imported.failed()).hasSize(1);
    assertThat(imported.failed().getFirst().title()).isEqualTo("失败源");
  }
}
