import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/api_client.dart';
import 'subscription_api.dart';
import 'subscription_list_arrivals.dart';
import 'subscription_models.dart';
import 'subscription_reading_queue.dart';

part 'subscription_article_controller.dart';

class SubscriptionController extends ChangeNotifier {
  SubscriptionController(this.api, this._authorized);

  final SubscriptionApi api;
  final bool Function() _authorized;
  bool _disposed = false;
  bool get active => !_disposed && _authorized();

  SubscriptionOverview overview = const SubscriptionOverview();
  SubscriptionScope scope = allSubscriptionSources;
  SubscriptionView view = SubscriptionView.unread;
  String searchQuery = '';
  bool overviewReady = false, pageReady = false;
  String? overviewError, listError, detailError;
  bool loadingPage = false, loadingMore = false, refreshing = false;
  bool get hasUpdates => _arrivals.hasPending;
  int get pendingUpdateCount => _arrivals.pendingCount;

  List<SubscriptionEntry> entries = const [];
  String? nextCursor;
  String? selection;
  bool opened = false, extracted = false, extracting = false;
  bool saving = false, verifyingSave = false;
  bool get patching => _entryWrites.containsKey(selection);
  SubscriptionDetail? detail;

  Timer? _timer;
  bool _foreground = true, _syncing = false;
  int _rangeEpoch = 0, _detailEpoch = 0, _writeEpoch = 0, _overviewEpoch = 0;
  String? _awaitingRead;
  SubscriptionReadingQueue? _readingQueue;
  final _entryWrites = <String, Future<SubscriptionEntry>>{};
  SubscriptionListArrivals _arrivals = SubscriptionListArrivals();

  List<SubscriptionEntry> get listEntries {
    final selected = detail?.entry;
    final queue = _readingQueue;
    if (!opened ||
        selected == null ||
        queue == null ||
        entries.any((row) => row.id == selected.id)) {
      return entries;
    }
    return queue.withSelectedRow(entries, selected);
  }

  Future<void> initialize() async {
    await Future.wait([loadOverview(), loadList()]);
    _scheduleSync();
  }

  void pause() {
    _foreground = false;
    _timer?.cancel();
  }

  void resume() {
    _foreground = true;
    unawaited(sync());
  }

  void _scheduleSync() {
    _timer?.cancel();
    if (!active || !_foreground) return;
    final frequent = overview.sources.any((source) => source.refreshing);
    _timer = Timer(
      Duration(seconds: frequent ? 3 : 45),
      frequent ? _pollRefreshProgress : sync,
    );
  }

  String _unreadSignature(SubscriptionOverview value) => [
    for (final source in value.sources) '${source.id}:${source.unreadCount}',
  ].join('|');

  Future<void> _pollRefreshProgress() async {
    if (!active || _syncing) return;
    _syncing = true;
    final before = overview;
    final hadRefreshing = before.sources.any((source) => source.refreshing);
    final beforeUnread = _unreadSignature(before);
    try {
      await loadOverview();
      if (!active || overviewError != null) return;
      final stillRefreshing = overview.sources.any(
        (source) => source.refreshing,
      );
      final unreadChanged = _unreadSignature(overview) != beforeUnread;
      if ((hadRefreshing && !stillRefreshing) || unreadChanged) {
        await Future.wait([loadList(passive: pageReady), _syncDetail()]);
      }
    } finally {
      _syncing = false;
      _scheduleSync();
    }
  }

  Future<void> sync() async {
    if (!active || _syncing) return;
    _syncing = true;
    try {
      await Future.wait([
        loadOverview(),
        loadList(passive: pageReady),
        _syncDetail(),
      ]);
    } finally {
      _syncing = false;
      _scheduleSync();
    }
  }

  Future<void> loadOverview() async {
    if (!active) return;
    final epoch = ++_overviewEpoch;
    try {
      final next = await api.overview();
      if (!active || epoch != _overviewEpoch) return;
      overview = next;
      overviewReady = true;
      overviewError = null;
    } on Exception catch (error) {
      if (!active || epoch != _overviewEpoch) return;
      overviewError = subscriptionError(error, '无法同步订阅来源。');
    }
    _notify();
  }

  Future<void> setSearchQuery(String next) async {
    final trimmed = next.trim();
    if (!active || trimmed == searchQuery) return;
    searchQuery = trimmed;
    _rangeEpoch++;
    _closeSelection();
    loadingPage = false;
    loadingMore = false;
    pageReady = false;
    entries = const [];
    nextCursor = null;
    _arrivals = SubscriptionListArrivals();
    await loadList();
  }

  Future<void> setRange({
    SubscriptionScope? source,
    SubscriptionView? filter,
  }) async {
    if (!active) return;
    if ((source == null || source == scope) &&
        (filter == null || filter == view)) {
      await sync();
      return;
    }
    scope = source ?? scope;
    view = filter ?? view;
    _rangeEpoch++;
    _closeSelection();
    loadingPage = false;
    loadingMore = false;
    pageReady = false;
    entries = const [];
    nextCursor = null;
    _arrivals = SubscriptionListArrivals();
    await Future.wait([loadOverview(), loadList()]);
  }

  Future<void> loadList({
    bool passive = false,
    bool preserveDepth = false,
  }) async {
    if (!active || loadingPage || (passive && loadingMore)) return;
    final range = _rangeEpoch, write = _writeEpoch;
    final currentScope = scope, currentView = view;
    final currentQuery = searchQuery.isEmpty ? null : searchQuery;
    final withhold = passive && pageReady && entries.isNotEmpty;
    loadingPage = true;
    listError = null;
    _notify();
    try {
      var page = await api.entries(
        currentScope,
        currentView,
        query: currentQuery,
      );
      if (!_currentRange(range) || write != _writeEpoch) return;
      final rows = <SubscriptionEntry>[];
      final seenIds = <String>{};
      void appendUnique(Iterable<SubscriptionEntry> items) {
        for (final item in items) {
          if (seenIds.add(item.id)) rows.add(item);
        }
      }

      appendUnique(page.items);
      bool lacksArrival(SubscriptionEntry row) => !_arrivals.isArrival(row);
      int countVisible() =>
          withhold ? rows.where(lacksArrival).length : rows.length;
      final depth = entries.length;
      if (preserveDepth || withhold) {
        var pages = 1;
        while (countVisible() < depth &&
            page.nextCursor != null &&
            pages <= (depth / 30).ceil() + 1) {
          final cursor = page.nextCursor;
          page = await api.entries(
            currentScope,
            currentView,
            query: currentQuery,
            cursor: cursor,
          );
          if (!_currentRange(range) || write != _writeEpoch) return;
          appendUnique(page.items);
          pages++;
          if (page.nextCursor == cursor) break;
        }
      }
      final arrivalIds = withhold
          ? rows.where(_arrivals.isArrival).map((row) => row.id).toList()
          : const <String>[];
      final visible = withhold ? rows.where(lacksArrival).toList() : rows;
      _readingQueue?.excludeArrivals(arrivalIds);
      _arrivals.recordPending(withhold ? arrivalIds : const []);
      _arrivals.recordExposed(visible, advanceWatermark: !withhold);
      nextCursor = page.nextCursor;
      _replaceList(visible);
      pageReady = true;
    } on Exception catch (error) {
      if (_currentRange(range)) listError = subscriptionError(error, '无法同步文章。');
    } finally {
      if (_currentRange(range)) {
        loadingPage = false;
        _notify();
      }
    }
  }

  void _replaceList(List<SubscriptionEntry> rows) {
    final previous = entries;
    final visible = [...rows];
    final id = selection;
    final oldIndex = previous.indexWhere((row) => row.id == id);
    if (opened && oldIndex >= 0 && !rows.any((row) => row.id == id)) {
      visible.insert(
        oldIndex.clamp(0, visible.length),
        detail?.entry ?? previous[oldIndex],
      );
    }
    entries = visible;
  }

  Future<void> loadMore() async {
    final cursor = nextCursor;
    if (!active || cursor == null || loadingMore || loadingPage) {
      return;
    }
    final range = _rangeEpoch, write = _writeEpoch;
    loadingMore = true;
    listError = null;
    _notify();
    try {
      final page = await api.entries(
        scope,
        view,
        query: searchQuery.isEmpty ? null : searchQuery,
        cursor: cursor,
      );
      if (!_currentRange(range) || write != _writeEpoch) return;
      final known = {
        for (final entry in entries) entry.id,
        ..._arrivals.pending,
      };
      final appended = page.items
          .where((entry) => known.add(entry.id))
          .toList();
      entries = [...entries, ...appended];
      _arrivals.recordExposed(appended, advanceWatermark: false);
      nextCursor = cursor == page.nextCursor ? null : page.nextCursor;
    } on Exception catch (error) {
      if (_currentRange(range)) {
        listError = subscriptionError(error, '无法加载后续文章。');
      }
    } finally {
      if (_currentRange(range)) {
        loadingMore = false;
        _notify();
      }
    }
  }

  Future<void> reloadAfterBatch() async {
    _rangeEpoch++;
    _writeEpoch++;
    loadingPage = false;
    loadingMore = false;
    _notify();
    await Future.wait(_entryWrites.keys.toList().map(_waitForEntryWrite));
    if (!active) return;
    await Future.wait([
      loadOverview(),
      loadList(preserveDepth: true),
      _syncDetail(),
    ]);
  }

  Future<void> refreshSource(String? sourceId) async {
    if (!active || refreshing) return;
    refreshing = true;
    _notify();
    try {
      await api.refresh(sourceId);
      await Future.wait([loadOverview(), loadList(passive: pageReady)]);
    } finally {
      refreshing = false;
      _scheduleSync();
      _notify();
    }
  }

  bool _currentDetail(int epoch) => active && _detailEpoch == epoch;
  bool _currentRange(int epoch) => active && _rangeEpoch == epoch;

  void _notify() {
    if (active) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

String subscriptionError(Object error, String fallback) =>
    error is ApiException ? error.message : fallback;
