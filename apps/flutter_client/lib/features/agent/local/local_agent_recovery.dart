part of 'local_agent_controller.dart';

/// Match staged submissions to local receipts before any explicit retry.
extension _LocalAgentRecovery on LocalAgentController {
  Future<void> _recover() async {
    // An accepted send can lose its IPC receipt. Reconcile operation IDs
    // before offering an explicit retry, especially for filesystem changes.
    final previous = current;
    final restored = <String, LocalThread>{};
    LocalThread? preferred;
    for (final record in await _storage.pending()) {
      if (_disposed) return;
      final pending = LocalSubmission.read(record);
      final id = pending.conversationId;
      // An unreadable thread can still contain this operation. Preserve its
      // outbox entry untouched without blocking the rest of the account.
      if (_unavailable(id)) continue;
      // Merge receipts for the same conversation in either order. A saved
      // turn whose outbox cleanup failed must not replace a later unsent one.
      final data = (restored[id]?.persisted ?? _history.containsKey(id))
          ? await _get(id, pending: pending)
          : null;
      if (_disposed) return;
      final thread =
          restored[id] ??
          (data == null
              ? LocalThread.pending(pending)
              : LocalThread.read(data));
      if (data?['accepted'] == true) {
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
      updated.restoreEarlier(old);
      if (old.pending == null && updated.pending == null) {
        updated.draft = old.draft;
        if (old.draft.isNotEmpty) updated.model = old.model;
      }
      restored[old.id] = updated;
    }
    if (_disposed) return;
    _threads.clear();
    restored.values.forEach(_track);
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
      if (!_disposed) _error = const LocalAgentFailure('outbox_cleanup');
    }
  }
}

/// Resume only work already accepted on this Mac, using each task's
/// original account model version and a freshly verified project grant.
extension LocalAgentWork on LocalAgentController {
  Future<void> resume() => _perform(() async {
    final thread = current;
    await _probe(thread);
    await _resumeIfReady(thread);
  });

  Future<void> _resumeIfReady(LocalThread thread) async {
    if (thread.resumeTarget == null ||
        thread.workspaceIssue != null ||
        _disposed) {
      return;
    }
    if (models.loading) {
      // Keep browsing, cancellation and project selection available offline.
      final target = thread.resumeTarget;
      unawaited(
        models.load().then((_) async {
          if (available &&
              thread == current &&
              thread.resumeTarget == target &&
              !models.failed) {
            await resume();
          }
        }),
      );
      return;
    }
    if (models.failed) return;
    final seen = <LocalResumeTarget>{};
    try {
      while (thread.resumeTarget != null) {
        final target = thread.resumeTarget!;
        if (!models.containsVersion(target.model)) return;
        if (!seen.add(target)) throw const LocalAgentFailure('incompatible');
        final revision = target.requiresMcp ? _mcp?.revision : null;
        if (target.requiresMcp && revision == null) return;
        final mcp = revision == null
            ? null
            : await _storage.mcpForRequest(revision);
        if (_disposed || current != thread) return;
        if (revision != null && revision != _mcp?.revision) {
          throw const LocalAgentFailure('mcp_changed');
        }
        final receipt = await _process.request('resume', {
          'conversationId': thread.id,
          'model': target.model.toJson(),
          'mcp': ?mcp,
          'workspace': ?thread.workspace,
          'workspaceIdentity': ?thread.workspaceIdentity,
        });
        if (_disposed || current != thread) return;
        // An approval or wake may precede this receipt. Keep the live thread.
        thread.acceptResume(receipt);
      }
    } on LocalAgentFailure catch (failure) {
      if (_disposed) return;
      ready = _process.connected;
      _error = failure;
    }
  }

  Future<void> stopBatch(String parent, String operation) => _perform(() async {
    final thread = current;
    if (thread.batchOperation(parent) != operation ||
        !thread.children.values.any((c) => c.taskId == parent && c.active)) {
      return;
    }
    await _stop(thread, parent, operationId: operation);
  });

  Future<void> stopChild(LocalChildReport child) => _perform(() async {
    final thread = current;
    final parent = child.taskId;
    final active = thread.children[child.id];
    if (active == null || active.taskId != parent || !thread.canStop(active)) {
      return;
    }
    await _stop(thread, parent, childId: child.id);
  });

  Future<void> _stop(
    LocalThread thread,
    String parent, {
    String? operationId,
    String? childId,
  }) async {
    assert((operationId == null) != (childId == null));
    final receipt = await _process.request(
      childId == null ? 'cancel' : 'cancelChild',
      {
        'conversationId': thread.id,
        'taskId': parent,
        'operationId': ?operationId,
        'childId': ?childId,
      },
    );
    if (_disposed) return;
    if (thread.suspended(parent)) {
      thread.acceptResume(receipt, cancelled: parent);
    }
    // A detached batch closes through child events only. Its previous done
    // estimate still includes the activity lock after the last worker stops.
    if (thread.contextUsage
        case {'canCompact': false, 'compactableTurns': int turns}
        when turns > 0 && !thread.hasWork) {
      try {
        final data = await _get(thread.id);
        if (!_disposed && current == thread && !thread.hasWork) {
          thread.contextUsage = data['contextUsage'] as LocalPayload?;
        }
      } on LocalAgentFailure {
        // The stop is confirmed independently of the optional estimate.
        thread.contextUsage = null;
      }
    }
  }

  AgentChildInstruction childInstruction(LocalChildReport child) {
    final conversation = current.id;
    final parent = child.taskId;
    return (operationId, content) async {
      final active = current.children[child.id];
      if (!available ||
          current.id != conversation ||
          current.suspended(parent) ||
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
