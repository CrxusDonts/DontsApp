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

/// Resume only work already accepted on this Mac. Credentials are restricted
/// to the selected model and a freshly verified grant for the same project.
extension LocalAgentWork on LocalAgentController {
  Future<void> resume() => _perform(() async {
    final thread = current;
    await _probe(thread);
    await _resumeIfReady(thread);
  });

  Future<void> _resumeIfReady(LocalThread thread) async {
    final target = thread.resumeTarget;
    if (target == null || thread.workspaceIssue != null || _disposed) return;
    try {
      final credentials = await _storage.resumeCredentials(
        target.provider,
        target.model,
      );
      if (_disposed || current != thread) return;
      models = credentials.models;
      final key = credentials.key;
      if (key == null) return;
      final receipt = await _process.request('resume', {
        'conversationId': thread.id,
        'provider': target.provider.name,
        'model': target.model,
        'apiKey': key,
        'workspace': ?thread.workspace,
        'workspaceIdentity': ?thread.workspaceIdentity,
      });
      if (_disposed || current != thread) return;
      // An approval or report may precede this receipt. Keep the live thread.
      thread.acceptResume(receipt);
    } on LocalAgentFailure catch (failure) {
      if (_disposed) return;
      ready = _process.connected;
      error = failure;
    }
  }

  Future<void> stopChild(LocalChildReport child) => _perform(() async {
    final parent = child.taskId;
    final active = current.children[child.id];
    if (parent == null || active?.taskId != parent || active?.running != true) {
      return;
    }
    await _process.request('cancelChild', {
      'conversationId': current.id,
      'taskId': parent,
      'childId': child.id,
    });
  });

  AgentChildInstruction childInstruction(LocalChildReport child) {
    final conversation = current.id;
    final parent = child.taskId;
    return (operationId, content) async {
      final active = current.children[child.id];
      if (!available ||
          current.id != conversation ||
          current.suspended(parent) ||
          parent == null ||
          active?.taskId != parent ||
          active?.running != true ||
          content.trim().isEmpty ||
          content.length > agentChildInstructionLimit) {
        return AgentGoalOutcome.rejected;
      }
      try {
        await _process.request('steerChild', {
          'conversationId': conversation,
          'taskId': parent,
          'childId': child.id,
          'operationId': operationId,
          'content': content,
        });
        return AgentGoalOutcome.acknowledged;
      } on LocalAgentFailure catch (failure) {
        return switch (failure.code) {
          'child_expired' ||
          'not_found' ||
          'invalid_request' ||
          'operation_conflict' => AgentGoalOutcome.rejected,
          _ => AgentGoalOutcome.unknown,
        };
      }
    };
  }
}
