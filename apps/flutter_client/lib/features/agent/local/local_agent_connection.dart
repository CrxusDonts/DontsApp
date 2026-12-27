part of 'local_agent_controller.dart';

extension _LocalConnection on LocalAgentController {
  Future<void> _browse() => _perform(() async {
    await _process.connect();
    final result = await _process.request('list');
    if (_disposed) return;
    _history.clear();
    _unopenedWork.clear();
    _staged.clear();
    for (final item in (result['conversations'] as List).cast<LocalPayload>()) {
      final id = item['id'] as String;
      final summary = {
        ...item,
        'updatedAt': DateTime.fromMillisecondsSinceEpoch(
          item['updatedAt'] as int,
          isUtc: true,
        ).toIso8601String(),
      };
      if (summary.remove('attention') case [final LocalPayload target]) {
        _unopenedWork[id] = {...target, 'status': 'resumable'};
      }
      _history[id] = summary;
    }
    // New, not-yet-acknowledged conversations have no SQLite row. Do not
    // reconcile a submission or open an existing conversation for a sidebar.
    for (final data in await _storage.pending()) {
      if (_disposed) return;
      if (data case {
        'conversationId': final String id,
        'content': final String text,
      }) {
        _staged[id] = {
          'id': id,
          'title': String.fromCharCodes(text.split('\n').first.runes.take(70)),
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
        };
      }
    }
    browsed = _process.connected;
  }, opening: true);

  Future<void> _activate({bool restoreCurrent = false}) {
    if (_disposed || ready) return Future.value();
    return _activating ??= _prepare(restoreCurrent)
        .whenComplete(() => _activating = null);
  }

  Future<void> _prepare(bool restoreCurrent) async {
    await browse();
    if (!browsed || _disposed) return;
    // Listing local history and recovering a draft do not require a network.
    unawaited(
      models.load(
        refresh:
            current.model != null ||
            _staged.isNotEmpty ||
            _unopenedWork.isNotEmpty,
      ),
    );
    await _perform(() async {
      await _recover();
      if (_disposed) return;
      _staged.clear();
      _selectedMcp = null;
      _mcp = null;
      try {
        final connection = await _storage.mcp();
        if (!_disposed) _mcp = connection;
      } on LocalAgentFailure catch (failure) {
        _error ??= failure;
      }
      if (_disposed) return;
      ready = _process.connected;
      if (restoreCurrent) {
        await _probe(current);
        await _resumeIfReady(current);
      }
    }, opening: true);
  }
}
