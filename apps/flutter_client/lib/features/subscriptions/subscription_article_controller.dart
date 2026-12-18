part of 'subscription_controller.dart';

extension SubscriptionArticleController on SubscriptionController {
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

  SubscriptionReadingQueue _captureReadingQueue() => SubscriptionReadingQueue(
    api,
    scope,
    view,
    searchQuery.isEmpty ? null : searchQuery,
    entries,
    nextCursor,
  )..excludeArrivals(_arrivals.pending);

  Future<void> patchEntryById(String id, {bool? read, bool? starred}) async {
    if (!active) return;
    if (detail?.entry.id == id) {
      await updateEntry(read: read, starred: starred);
      return;
    }
    final prior = _entryWrites[id];
    late final Future<SubscriptionEntry> request;
    request = () async {
      if (prior != null) {
        try {
          await prior;
        } on Exception {
          // Proceed with the latest user write even if an earlier write failed.
        }
      }
      _writeEpoch++;
      final result = await api.updateEntry(id, read: read, starred: starred);
      if (!active) return result;
      _writeEpoch++;
      _replaceRow(result);
      unawaited(loadOverview());
      return result;
    }();
    _entryWrites[id] = request;
    _notify();
    try {
      await request;
    } finally {
      if (identical(_entryWrites[id], request)) {
        _entryWrites.remove(id);
        _notify();
      }
    }
  }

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
        extracting ||
        saving) {
      return;
    }
    _awaitingRead = null;
    if (!detail!.entry.read) await updateEntry(read: true);
  }

  Future<void> updateEntry({bool? read, bool? starred}) async {
    final shown = detail;
    if (!active || shown == null || extracting || saving) return;
    if (read != null) _awaitingRead = null;
    final id = shown.entry.id;
    final generation = _detailEpoch;
    final prior = _entryWrites[id];
    late final Future<SubscriptionEntry> request;
    request = () async {
      if (prior != null) {
        try {
          await prior;
        } on Exception {
          // Proceed with the latest user write even if an earlier write failed.
        }
      }
      if (!active || !_currentDetail(generation)) {
        return detail?.entry ?? shown.entry;
      }
      _writeEpoch++;
      final result = await api.updateEntry(id, read: read, starred: starred);
      if (!active) return result;
      _writeEpoch++;
      _replaceRow(result);
      if (_currentDetail(generation)) detail = detail?.withEntry(result);
      unawaited(loadOverview());
      return result;
    }();
    _entryWrites[id] = request;
    _notify();
    try {
      await request;
    } finally {
      if (identical(_entryWrites[id], request)) {
        _entryWrites.remove(id);
        _notify();
      }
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
    if (!active || current == null || saving || extracting) {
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
}
