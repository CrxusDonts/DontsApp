import 'dart:async';

import 'package:dontsapp_client/data/api_client.dart';
import 'package:dontsapp_client/features/subscriptions/subscription_api.dart';
import 'package:dontsapp_client/features/subscriptions/subscription_controller.dart';
import 'package:dontsapp_client/features/subscriptions/subscription_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/subscriptions_fixture.dart';

class _DelayedPage extends SubscriptionApi {
  _DelayedPage(this.fixture) : super(fixture.client);
  final SubscriptionsFixture fixture;
  final next = Completer<SubscriptionPage>();

  @override
  Future<SubscriptionPage> entries(
    SubscriptionScope scope,
    SubscriptionView view, {
    String? cursor,
    String? query,
  }) async {
    if (cursor != null) return next.future;
    return (
      items: fixture.rows.take(2).map(SubscriptionEntry.fromJson).toList(),
      nextCursor: 'older',
    );
  }
}

class _PagedEntries extends SubscriptionApi {
  _PagedEntries(this.fixture) : super(fixture.client);

  final SubscriptionsFixture fixture;
  final cursors = <String?>[];
  bool failNextPage = false;

  @override
  Future<SubscriptionPage> entries(
    SubscriptionScope scope,
    SubscriptionView view, {
    String? cursor,
    String? query,
  }) async {
    cursors.add(cursor);
    if (cursor != null && failNextPage) {
      failNextPage = false;
      throw const ApiException(message: '连接中断');
    }
    return super.entries(scope, view, cursor: cursor, query: query);
  }
}

class _PollingAndConcurrencyApi extends SubscriptionApi {
  _PollingAndConcurrencyApi(this.fixture) : super(fixture.client);

  final SubscriptionsFixture fixture;
  int overviewCalls = 0;
  int entriesCalls = 0;
  int detailCalls = 0;
  bool refreshing = false;
  bool duplicateBetweenPages = false;
  Completer<void>? patchGate;

  @override
  Future<SubscriptionOverview> overview() async {
    overviewCalls++;
    final base = await super.overview();
    if (!refreshing) return base;
    return SubscriptionOverview(
      groups: base.groups,
      sources: [
        for (final s in base.sources)
          SubscriptionSource.fromJson({
            'id': s.id,
            'title': s.title,
            'feedUrl': s.feedUrl,
            'siteUrl': s.siteUrl,
            'groupId': s.groupId,
            'active': s.active,
            'unreadCount': s.unreadCount,
            'lastSuccessAt': s.lastSuccessAt?.toUtc().toIso8601String(),
            'lastError': s.lastError,
            'refreshing': true,
          }),
      ],
    );
  }

  @override
  Future<SubscriptionPage> entries(
    SubscriptionScope scope,
    SubscriptionView view, {
    String? cursor,
    String? query,
  }) async {
    entriesCalls++;
    final page = await super.entries(scope, view, cursor: cursor, query: query);
    if (duplicateBetweenPages && cursor != null && page.items.isNotEmpty) {
      final overlap = SubscriptionEntry.fromJson(fixture.rows.first);
      return (items: [overlap, ...page.items], nextCursor: page.nextCursor);
    }
    return page;
  }

  @override
  Future<SubscriptionDetail> detail(String id) {
    detailCalls++;
    return super.detail(id);
  }

  @override
  Future<SubscriptionEntry> updateEntry(
    String id, {
    bool? read,
    bool? starred,
  }) async {
    if (patchGate != null) {
      final gate = patchGate!;
      patchGate = null;
      await gate.future;
    }
    return super.updateEntry(id, read: read, starred: starred);
  }
}

void main() {
  test(
    'pending pagination does not advance a different selected article',
    () async {
      final fixture = SubscriptionsFixture(articles: 3);
      final api = _DelayedPage(fixture);
      final reader = SubscriptionController(api, api.client.sessionGuard());
      addTearDown(reader.dispose);
      await reader.initialize();
      await reader.open('entry-1', preview: true);

      final stepping = reader.step(1);
      expect(reader.loadingNext, true);
      await reader.open('entry-0');
      api.next.complete((
        items: [SubscriptionEntry.fromJson(fixture.rows.last)],
        nextCursor: null,
      ));
      await stepping;
      expect(reader.selection, 'entry-0');
      expect(reader.adjacent(1)?.id, 'entry-1');
    },
  );

  test('passive backfill cannot replace the reading page cursor', () async {
    final fixture = SubscriptionsFixture(articles: 9, pageSize: 3);
    final api = _PagedEntries(fixture);
    final reader = SubscriptionController(api, api.client.sessionGuard());
    addTearDown(reader.dispose);
    await reader.initialize();
    await reader.open('entry-0');
    await reader.confirmDisplayed('entry-0');
    await reader.step(1);
    await reader.confirmDisplayed('entry-1');

    await reader.sync();
    expect(reader.nextCursor, 'entry-4');
    expect(reader.entries.map((row) => row.id), [
      'entry-1',
      'entry-2',
      'entry-3',
      'entry-4',
    ]);

    await reader.step(1);
    expect(reader.selection, 'entry-2');
    await reader.confirmDisplayed('entry-2');
    await reader.step(1);
    expect(api.cursors.last, 'entry-2');
    expect(reader.selection, 'entry-3');
    await reader.step(1);
    expect(reader.selection, 'entry-4');
    await reader.step(-1);
    expect(reader.selection, 'entry-3');
  });

  test('pending older arrival waits for an explicit open', () async {
    final fixture = SubscriptionsFixture(articles: 8, pageSize: 3);
    final api = _PagedEntries(fixture);
    final reader = SubscriptionController(api, api.client.sessionGuard());
    addTearDown(reader.dispose);
    await reader.initialize();
    await reader.open('entry-0');
    await reader.confirmDisplayed('entry-0');
    fixture.rows.insert(3, {
      ...fixture.rows[3],
      'id': 'entry-arrived',
      'discoveredAt': DateTime.now().toUtc().toIso8601String(),
    });
    await reader.sync();
    expect(reader.hasUpdates, true);
    expect(
      reader.entries.map((row) => row.id),
      isNot(contains('entry-arrived')),
    );

    await reader.loadList(preserveDepth: true);
    expect(reader.hasUpdates, false);
    expect(reader.entries.map((row) => row.id), contains('entry-arrived'));

    await reader.step(1);
    expect(reader.selection, 'entry-1');
    await reader.step(1);
    expect(reader.selection, 'entry-2');
    await reader.step(1);
    expect(reader.selection, 'entry-3');

    await reader.open('entry-arrived');
    expect(reader.adjacent(-1)?.id, 'entry-2');
  });

  test(
    'reader-only page keeps the selected row until returning to list',
    () async {
      final fixture = SubscriptionsFixture(articles: 9, pageSize: 3);
      final api = _PagedEntries(fixture);
      final reader = SubscriptionController(api, api.client.sessionGuard());
      addTearDown(reader.dispose);
      await reader.initialize();
      await reader.open('entry-2');
      fixture.rows.insert(0, {
        ...fixture.rows.first,
        'id': 'entry-arrived',
        'discoveredAt': DateTime.now().toUtc().toIso8601String(),
      });
      await reader.sync();
      expect(reader.hasUpdates, true);

      await reader.step(1);
      await reader.step(1);
      await reader.step(1);
      expect(reader.selection, 'entry-5');
      expect(reader.entries.map((row) => row.id), isNot(contains('entry-5')));
      expect(reader.listEntries.last.id, 'entry-5');
      expect(
        reader.listEntries.map((row) => row.id),
        isNot(contains('entry-arrived')),
      );

      reader.closeArticle();
      expect(
        reader.listEntries.map((row) => row.id),
        isNot(contains('entry-5')),
      );
    },
  );

  test('next page failure stays retryable until the last article', () async {
    final fixture = SubscriptionsFixture(articles: 4, pageSize: 3);
    final api = _PagedEntries(fixture);
    final reader = SubscriptionController(api, api.client.sessionGuard());
    addTearDown(reader.dispose);
    await reader.initialize();
    await reader.open('entry-2');
    api.failNextPage = true;

    await reader.step(1);
    expect(reader.selection, 'entry-2');
    expect(reader.nextPageError, '连接中断');
    expect(reader.hasNext, true);
    expect(reader.listError, isNull);

    await reader.step(1);
    expect(reader.selection, 'entry-3');
    expect(reader.nextPageError, isNull);
    expect(reader.hasNext, false);
    expect(reader.listEntries.last.id, 'entry-3');
    expect(api.cursors.take(3), [null, 'entry-2', 'entry-2']);
  });

  test(
    'batch undo updates open detail without marking it read again',
    () async {
      final fixture = SubscriptionsFixture(articles: 4);
      final api = _PagedEntries(fixture);
      final reader = SubscriptionController(api, api.client.sessionGuard());
      addTearDown(reader.dispose);
      await reader.initialize();
      final batch = await api.previewBatch(reader.scope, reader.view);
      await reader.open('entry-0');
      await api.applyBatch(batch.id);
      await reader.reloadAfterBatch();
      await reader.confirmDisplayed('entry-0');
      expect(reader.detail?.entry.read, true);

      await api.undoBatch(batch.id);
      await reader.reloadAfterBatch();
      await reader.confirmDisplayed('entry-0');
      expect(reader.detail?.entry.read, false);
      expect(reader.entries.first.read, false);
      expect(
        fixture.requests.where((request) => request.method == 'PATCH'),
        isEmpty,
      );
      await reader.step(1);
      expect(reader.selection, 'entry-1');
    },
  );

  test(
    'source movement and activation each preserve the other field',
    () async {
      final fixture = SubscriptionsFixture()..archived = true;
      final api = SubscriptionApi(fixture.client);
      final moved = await api.moveSource('source-1', 'group-1');
      expect(moved.active, false);
      expect(moved.groupId, 'group-1');
      expect(fixture.requests.last.data, {'groupId': 'group-1'});

      final restored = await api.setSourceActive('source-1', true);
      expect(restored.groupId, 'group-1');
      expect(restored.active, true);
      expect(fixture.requests.last.data, {'active': true});

      await api.moveSource('source-1', null);
      expect(fixture.requests.last.data, {'groupId': null});
      expect(fixture.groupId, isNull);
      expect(fixture.archived, false);
    },
  );

  test(
    'text excerpts use code points and linked full snapshots use UTF-16',
    () {
      final original = SubscriptionsFixture(articles: 1).rows.single;
      SubscriptionDetail detail(
        String? url,
        SubscriptionContentKind kind,
        int length,
      ) => SubscriptionDetail(
        entry: SubscriptionEntry.fromJson({...original, 'url': url}),
        version: 'fixture-version',
        kind: kind,
        markdown: '😀' * length,
      );
      const link = 'https://source.example/article';
      expect(
        detail(null, SubscriptionContentKind.body, 20000).needsExcerpt(false),
        false,
      );
      expect(
        detail(null, SubscriptionContentKind.body, 20001).needsExcerpt(false),
        true,
      );
      expect(
        detail(
          link,
          SubscriptionContentKind.summary,
          20000,
        ).needsExcerpt(false),
        false,
      );
      expect(
        detail(link, SubscriptionContentKind.body, 60000).needsExcerpt(false),
        false,
      );
      expect(
        detail(link, SubscriptionContentKind.body, 60001).needsExcerpt(false),
        true,
      );
    },
  );

  test('refresh polling only checks overview until refresh finishes or unread changes', () async {
    final fixture = SubscriptionsFixture(articles: 3);
    final api = _PollingAndConcurrencyApi(fixture)..refreshing = true;
    final reader = SubscriptionController(api, api.client.sessionGuard());
    addTearDown(reader.dispose);
    await reader.initialize();
    expect(api.overviewCalls, 1);
    expect(api.entriesCalls, 1);

    // Simulate 3s refresh poll while still refreshing and unread unchanged.
    await Future<void>.delayed(const Duration(milliseconds: 3100));
    expect(api.overviewCalls, 2);
    expect(api.entriesCalls, 1);
    expect(api.detailCalls, 0);

    // Now refresh completes: next 3s poll triggers list sync.
    api.refreshing = false;
    await Future<void>.delayed(const Duration(milliseconds: 3100));
    expect(api.overviewCalls, 3);
    expect(api.entriesCalls, 2);
  });

  test(
    'empty initial list merges background arrivals directly without hasUpdates',
    () async {
      final fixture = SubscriptionsFixture(articles: 0);
      final api = _PagedEntries(fixture);
      final reader = SubscriptionController(api, api.client.sessionGuard());
      addTearDown(reader.dispose);
      await reader.initialize();
      expect(reader.entries, isEmpty);
      expect(reader.hasUpdates, false);

      fixture.rows.add({
        'id': 'entry-new',
        'sourceId': 'source-1',
        'sourceTitle': '工程手记',
        'title': '空列表后的首篇新文章',
        'author': '林舟',
        'url': 'https://source.example/article-new',
        'publishedAt': DateTime.now().toUtc().toIso8601String(),
        'discoveredAt': DateTime.now().toUtc().toIso8601String(),
        'preview': '摘要',
        'read': false,
        'starred': false,
        'captureId': null,
        'captureTrashed': false,
      });
      await reader.sync();
      expect(reader.hasUpdates, false);
      expect(reader.entries.map((row) => row.id), ['entry-new']);
    },
  );

  test('hasUpdates does not block loadMore pagination', () async {
    final fixture = SubscriptionsFixture(articles: 6, pageSize: 3);
    final api = _PagedEntries(fixture);
    final reader = SubscriptionController(api, api.client.sessionGuard());
    addTearDown(reader.dispose);
    await reader.initialize();
    expect(reader.entries, hasLength(3));
    expect(reader.nextCursor, 'entry-2');

    fixture.rows.insert(0, {
      ...fixture.rows.first,
      'id': 'entry-arrived',
      'discoveredAt': DateTime.now().toUtc().toIso8601String(),
    });
    await reader.sync();
    expect(reader.hasUpdates, true);
    expect(reader.pendingUpdateCount, 1);

    await reader.loadMore();
    expect(reader.entries.map((row) => row.id), [
      'entry-0',
      'entry-1',
      'entry-2',
      'entry-3',
      'entry-4',
      'entry-5',
    ]);
  });

  test('loadList deduplicates overlapping entries across pages', () async {
    final fixture = SubscriptionsFixture(articles: 6, pageSize: 3);
    final api = _PollingAndConcurrencyApi(fixture);
    final reader = SubscriptionController(api, api.client.sessionGuard());
    addTearDown(reader.dispose);
    await reader.initialize();
    await reader.loadMore();
    expect(reader.entries, hasLength(6));

    api.duplicateBetweenPages = true;
    await reader.loadList(preserveDepth: true);
    final ids = reader.entries.map((row) => row.id).toList();
    expect(ids.toSet(), hasLength(ids.length));
    expect(ids, hasLength(6));
  });

  test(
    'concurrent patching does not swallow star, extract, or save requests',
    () async {
      final fixture = SubscriptionsFixture(articles: 2);
      final api = _PollingAndConcurrencyApi(fixture);
      final reader = SubscriptionController(api, api.client.sessionGuard());
      addTearDown(reader.dispose);
      await reader.initialize();
      await reader.open('entry-0');

      final gate = Completer<void>();
      api.patchGate = gate;
      final readFuture = reader.confirmDisplayed('entry-0');
      expect(reader.patching, true);

      // Concurrent star, extract, and save while read PATCH is in flight.
      final starFuture = reader.updateEntry(starred: true);
      await reader.extractArticle();
      expect(reader.extracted, true);
      final saved = await reader.saveArticle();
      expect(saved?.captureId, 'capture-1');

      gate.complete();
      await Future.wait([readFuture, starFuture]);
      expect(reader.detail?.entry.read, true);
      expect(reader.detail?.entry.starred, true);
    },
  );
}
