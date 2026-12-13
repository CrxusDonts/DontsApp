import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/api_client.dart';
import 'subscription_api.dart';
import 'subscription_list_arrivals.dart';
import 'subscription_models.dart';
import 'subscription_reading_queue.dart';

class SubscriptionController extends ChangeNotifier {
  SubscriptionController(this.api, this._authorized);

  final SubscriptionApi api;
  final bool Function() _authorized;
  bool _disposed = false;
  bool get active => !_disposed && _authorized();

  SubscriptionOverview overview = const SubscriptionOverview();
  SubscriptionScope scope = allSubscriptionSources;
  SubscriptionView view = SubscriptionView.unread;
  bool overviewReady = false, pageReady = false;
  String? overviewError, listError, detailError;
  bool loadingPage = false, loadingMore = false, refreshing = false;
  bool get hasUpdates => _arrivals.hasPending;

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
    _timer = Timer(Duration(seconds: frequent ? 3 : 45), sync);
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
    loadingPage = true;
    listError = null;
    _notify();
    try {
      var page = await api.entries(currentScope, currentView);
      if (!_currentRange(range) || write != _writeEpoch) return;
      final rows = [...page.items];
      bool lacksArrival(SubscriptionEntry row) => !_arrivals.isArrival(row);
      int countVisible() =>
          passive ? rows.where(lacksArrival).length : rows.length;
      final depth = entries.length;
      if (preserveDepth || passive) {
        var pages = 1;
        while (countVisible() < depth &&
            page.nextCursor != null &&
            pages <= (depth / 30).ceil() + 1) {
          final cursor = page.nextCursor;
          page = await api.entries(currentScope, currentView, cursor: cursor);
          if (!_currentRange(range) || write != _writeEpoch) return;
          rows.addAll(page.items);
          pages++;
          if (page.nextCursor == cursor) break;
        }
      }
      final arrivalIds = pageReady
          ? rows.where(_arrivals.isArrival).map((row) => row.id).toList()
          : const <String>[];
      final visible = passive ? rows.where(lacksArrival).toList() : rows;
      _readingQueue?.excludeArrivals(arrivalIds);
      _arrivals.recordPending(passive ? arrivalIds : const []);
      _arrivals.recordExposed(visible, advanceWatermark: !passive);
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
    if (!active || cursor == null || loadingMore || loadingPage || hasUpdates) {
      return;
    }
    final range = _rangeEpoch, write = _writeEpoch;
    loadingMore = true;
    listError = null;
    _notify();
    try {
      final page = await api.entries(scope, view, cursor: cursor);
      if (!_currentRange(range) || write != _writeEpoch) return;
      final known = {for (final entry in entries) entry.id};
      entries = [
        ...entries,
        ...page.items.where((entry) => known.add(entry.id)),
      ];
      _arrivals.recordExposed(page.items, advanceWatermark: false);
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

  Future<void> _syncDetail() async {
    final current = detail;
    if (!active || current == null || saving || extracting) return;
    final generation = _detailEpoch;
    await _waitForEntryWrite(current.entry.id);
    if (!_currentDetail(generation) || saving || extracting) return;
    final write = _writeEpoch;
    try {
      final result = await api.detail(current.entry.id);
      if (_currentDetail(generation) &&
          write == _writeEpoch &&
          !extracting &&
          !saving) {
        detail = result;
        if (result.extractedMarkdown == null) extracted = false;
        _replaceRow(result.entry);
        _notify();
      }
    } on Exception {
      // A failing background detail refresh leaves the opened article readable.
    }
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

  Future<void> open(String id, {bool preview = false}) async {
    if (!active) return;
    if (id == selection && detail != null) {
      if (preview || opened) return;
      _readingQueue = _captureReadingQueue();
      opened = true;
      _awaitingRead = id;
      _notify();
      return;
    }
    _readingQueue = preview ? null : _captureReadingQueue();
    await _openArticle(id, preview: preview);
  }

  Future<void> retryArticle() async {
    if (selection case final id?) {
      await _openArticle(id, preview: !opened);
    }
  }

  SubscriptionReadingQueue _captureReadingQueue() =>
      SubscriptionReadingQueue(api, scope, view, entries, nextCursor)
        ..excludeArrivals(_arrivals.pending);

  Future<void> _openArticle(String id, {bool preview = false}) async {
    if (!active) return;
    if (selection != id) _pruneSelection();
    final generation = ++_detailEpoch;
    selection = id;
    opened = !preview;
    _awaitingRead = opened ? id : null;
    detail = null;
    detailError = null;
    extracted = false;
    extracting = false;
    saving = false;
    verifyingSave = false;
    _notify();
    try {
      SubscriptionDetail result;
      int write;
      do {
        await _waitForEntryWrite(id);
        if (!_currentDetail(generation)) return;
        write = _writeEpoch;
        result = await api.detail(id);
        if (!_currentDetail(generation)) return;
      } while (write != _writeEpoch);
      detail = result;
      _replaceRow(result.entry);
      if (opened && !entries.any((row) => row.id == id)) unawaited(loadMore());
    } on Exception catch (error) {
      if (!_currentDetail(generation)) return;
      detailError = subscriptionError(error, '无法打开这篇文章。');
    }
    _notify();
  }

  void closeArticle() {
    _pruneSelection();
    _closeSelection();
    _notify();
  }

  void _closeSelection() {
    _detailEpoch++;
    selection = null;
    _awaitingRead = null;
    _readingQueue = null;
    detail = null;
    detailError = null;
    opened = false;
    extracted = false;
    extracting = false;
    saving = false;
    verifyingSave = false;
  }

  void _pruneSelection() {
    final id = selection;
    if (id == null) return;
    entries = entries
        .where(
          (entry) =>
              entry.id != id ||
              switch (view) {
                SubscriptionView.unread => !entry.read,
                SubscriptionView.starred => entry.starred,
                SubscriptionView.all => true,
              },
        )
        .toList();
  }

  SubscriptionEntry? adjacent(int delta) {
    final queue = _readingQueue;
    if (queue != null) return queue.adjacent(selection, delta);
    final index = entries.indexWhere((row) => row.id == selection);
    final target = index + delta;
    return index >= 0 && target >= 0 && target < entries.length
        ? entries[target]
        : null;
  }

  bool get hasNext =>
      selection != null &&
      (adjacent(1) != null || (_readingQueue?.hasMore ?? nextCursor != null));

  bool get loadingNext =>
      (_readingQueue?.loading ?? false) && adjacent(1) == null;
  String? get nextPageError =>
      adjacent(1) == null ? _readingQueue?.error : null;

  Future<void> step(int delta) async {
    if (!active || selection == null) return;
    final queue = _readingQueue ??= _captureReadingQueue();
    final generation = _detailEpoch;
    if (delta > 0 && adjacent(delta) == null && queue.hasMore) {
      if (queue.loading) return;
      queue.loading = true;
      queue.error = null;
      _notify();
      try {
        while (_currentDetail(generation) &&
            identical(queue, _readingQueue) &&
            adjacent(delta) == null &&
            queue.hasMore) {
          await queue.loadNextPage();
        }
      } on Exception catch (error) {
        queue.error = subscriptionError(error, '无法加载后续文章。');
      } finally {
        queue.loading = false;
        if (identical(queue, _readingQueue)) _notify();
      }
    }
    if (!_currentDetail(generation) || !identical(queue, _readingQueue)) return;
    if (adjacent(delta) case final next?) {
      await _openArticle(next.id);
    }
  }

  Future<void> confirmDisplayed(String id) async {
    if (!active ||
        _awaitingRead != id ||
        detail?.entry.id != id ||
        patching ||
        extracting ||
        saving) {
      return;
    }
    _awaitingRead = null;
    if (!detail!.entry.read) await updateEntry(read: true);
  }

  Future<void> updateEntry({bool? read, bool? starred}) async {
    final shown = detail;
    if (!active || shown == null || patching || extracting || saving) return;
    if (read != null) _awaitingRead = null;
    final id = shown.entry.id;
    final generation = _detailEpoch;
    _writeEpoch++;
    final request = api.updateEntry(id, read: read, starred: starred);
    _entryWrites[id] = request;
    _notify();
    try {
      final result = await request;
      if (!active) return;
      _writeEpoch++;
      _replaceRow(result);
      if (_currentDetail(generation)) detail = detail?.withEntry(result);
      unawaited(loadOverview());
    } finally {
      _entryWrites.remove(id);
      _notify();
    }
  }

  Future<void> _waitForEntryWrite(String id) async {
    try {
      await _entryWrites[id];
    } on Exception {
      // The reader still needs the server state if a previous write failed.
    }
  }

  Future<void> extractArticle() async {
    final current = detail;
    if (!active ||
        current == null ||
        current.entry.url == null ||
        extracting ||
        patching ||
        saving) {
      return;
    }
    if (current.extractedMarkdown != null) {
      extracted = true;
      _notify();
      return;
    }
    final generation = _detailEpoch;
    extracting = true;
    _notify();
    try {
      final result = await api.extract(current.entry.id);
      if (!_currentDetail(generation)) return;
      detail = result;
      extracted = result.extractedMarkdown?.isNotEmpty ?? false;
      if (!extracted) throw const ApiException(message: '未能提取到正文。');
    } finally {
      if (_currentDetail(generation)) {
        extracting = false;
        _notify();
      }
    }
  }

  void showFeedContent() {
    extracted = false;
    _notify();
  }

  Future<SubscriptionSaved?> saveArticle({String? excerpt}) async {
    final current = detail;
    if (!active || current == null || saving || patching || extracting) {
      return null;
    }
    final generation = _detailEpoch;
    final useExtracted = extracted;
    saving = true;
    _notify();
    try {
      final saved = await api.save(
        current,
        extracted: useExtracted,
        excerpt: excerpt,
      );
      if (!active) return null;
      _applySaved(current, saved, generation);
      return saved;
    } on ApiException catch (error) {
      if (!_currentDetail(generation)) return null;
      if (error.statusCode == 409) {
        final fresh = await api.detail(current.entry.id);
        if (_currentDetail(generation)) {
          detail = fresh;
          if (fresh.extractedMarkdown == null) extracted = false;
        }
        throw const ApiException(message: '文章内容已更新，请检查后再次存入。');
      }
      if (error.statusCode != null &&
          !const {408, 500, 502, 503, 504, 524}.contains(error.statusCode)) {
        rethrow;
      }
      verifyingSave = true;
      _notify();
      final fresh = await api.detail(current.entry.id);
      if (!_currentDetail(generation)) return null;
      detail = fresh;
      if (fresh.extractedMarkdown == null) extracted = false;
      final id = fresh.entry.captureId;
      if (id == null) rethrow;
      final saved = (captureId: id, trashed: fresh.entry.captureTrashed);
      _applySaved(fresh, saved, generation);
      return saved;
    } finally {
      if (_currentDetail(generation)) {
        saving = false;
        verifyingSave = false;
        _notify();
      }
    }
  }

  void _applySaved(
    SubscriptionDetail current,
    SubscriptionSaved saved,
    int generation,
  ) {
    final entry = current.entry.saved(saved);
    _writeEpoch++;
    _replaceRow(entry);
    if (_currentDetail(generation)) detail = detail?.withEntry(entry);
  }

  void _replaceRow(SubscriptionEntry updated) {
    final retain =
        updated.id == selection && opened ||
        switch (view) {
          SubscriptionView.all => true,
          SubscriptionView.unread => !updated.read,
          SubscriptionView.starred => updated.starred,
        };
    entries = [
      for (final entry in entries)
        if (entry.id != updated.id) entry else if (retain) updated,
    ];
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
