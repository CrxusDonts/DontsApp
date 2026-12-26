part of 'local_agent_controller.dart';

/// Match staged submissions to local receipts before any explicit retry.
extension _LocalAgentRecovery on LocalAgentController {
  Future<void> _recover() async {
    // An accepted send can lose its IPC receipt. Reconcile operation IDs
    // before offering an explicit retry, especially for filesystem changes.
    final previous = current;
    final restored = <String, LocalThread>{};
    LocalThread? preferred;
    for (final data in await _storage.pending()) {
      if (_disposed) return;
      final pending = LocalSubmission.read(data);
      final id = pending.conversationId;
      // An unreadable thread can still contain this operation. Preserve its
      // outbox entry untouched without blocking the rest of the account.
      if (_unavailable(id)) continue;
      // Merge receipts for the same conversation in either order. A saved
      // turn whose outbox cleanup failed must not replace a later unsent one.
      final thread =
          restored[id] ??
          (_history.containsKey(id)
              ? await _read(id)
              : LocalThread.pending(pending));
      if (_disposed) return;
      final accepted = thread.messages
          .where(
            (message) =>
                message.user && message.operationId == pending.operationId,
          )
          .firstOrNull;
      if (accepted != null && accepted.text == pending.content) {
        await _confirmAccepted(pending);
        if (_disposed) return;
      } else {
        if (thread.pending != null &&
            thread.pending!.operationId != pending.operationId) {
          throw const LocalAgentFailure('operation_conflict');
        }
        thread.recover(pending);
        _remember(thread, pending.content);
      }
      restored[id] = thread;
      if (preferred == null || thread.pending != null) preferred = thread;
    }
    // Keep parked drafts until the full readback succeeds. A stale receipt
    // for an earlier message can coexist with a newer, unsent draft.
    for (final old in _threads.values) {
      if (_disposed) return;
      if (_unavailable(old.id)) continue;
      if (old.id != previous.id && old.draft.isEmpty) continue;
      if (!_history.containsKey(old.id)) {
        if (!old.persisted && old.pending == null) {
          restored[old.id] = old;
          _remember(old, old.draft);
        }
        continue;
      }
      final updated = restored[old.id] ?? await _read(old.id);
      if (_disposed) return;
      if (old.pending == null && updated.pending == null) {
        updated.draft = old.draft;
      }
      restored[old.id] = updated;
    }
    if (_disposed) return;
    _threads
      ..clear()
      ..addAll(restored);
    if (_unavailable(_draft.id)) _draft = LocalThread.draft();
    if (previous == _draft &&
        (_draft.draft.isNotEmpty || _draft.workspace != null)) {
      preferred = _draft;
    }
    current = restored[previous.id] ?? preferred ?? _draft;
    if (_threads.containsKey(_draft.id)) _draft = LocalThread.draft();
  }

  Future<void> _confirmAccepted(LocalSubmission submission) async {
    try {
      await _storage.confirm(submission);
    } catch (_) {
      // Receipt cleanup is best effort. Never re-offer an accepted send.
      if (!_disposed) error = const LocalAgentFailure('outbox_cleanup');
    }
  }
}
