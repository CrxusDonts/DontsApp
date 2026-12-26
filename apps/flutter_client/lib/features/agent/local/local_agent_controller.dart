import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'local_agent_process.dart';
import 'local_agent_report.dart';
import 'local_agent_storage.dart';
import 'local_agent_thread.dart';

/// Owned by the authenticated app session, not by the route. A task can keep
/// running while the user looks at a different conversation or document.
class LocalAgentController extends ChangeNotifier {
  LocalAgentController(this._storage, {LocalAgentProcess? process})
    : _process = process ?? LocalAgentProcess(_storage.scope) {
    _subscription = _process.events.listen(_onEvent);
  }

  final LocalAgentStorage _storage;
  final LocalAgentProcess _process;
  late final StreamSubscription<LocalPayload> _subscription;
  final _threads = <String, LocalThread>{};
  final _history = <String, LocalPayload>{};
  LocalThread _draft = LocalThread.draft();
  late LocalThread current = _draft;
  LocalModels models = const LocalModels();
  LocalAgentFailure? error;
  bool _disposed = false;
  bool busy = false;
  bool ready = false;
  bool get available => ready && !_disposed && !busy;
  bool get closed => _disposed;
  bool get running => _threads.values.any((thread) => thread.running);
  bool get awaitingApproval =>
      _threads.values.any((thread) => thread.approval != null);

  List<LocalPayload> get conversations => [
    for (final entry in _history.entries)
      {
        ...entry.value,
        if (_threads[entry.key] case final thread? when thread.running)
          'attention': [
            {
              'kind': thread.approval != null ? 'approval' : 'task',
              'taskId': thread.taskId,
              'status': 'running',
            },
          ],
      },
  ];

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _perform(
    Future<void> Function() action, {
    bool opening = false,
  }) async {
    if (_disposed || busy || (!ready && !opening)) return;
    busy = true;
    error = null;
    _notify();
    try {
      await action();
    } catch (failure) {
      if (_disposed) return;
      error = failure is LocalAgentFailure
          ? failure
          : const LocalAgentFailure('storage_error');
      if (opening || !_process.connected) ready = false;
    } finally {
      busy = false;
      _notify();
    }
  }

  void dismiss() {
    error = null;
    _notify();
  }

  Future<LocalPayload> manageMemory(LocalPayload params) async {
    if (_disposed || !ready) throw const LocalAgentFailure('disconnected');
    final result = await _process.request('memory', params);
    if (_disposed) throw const LocalAgentFailure('disconnected');
    if (result case {'revision': int _, 'enabled': bool _, 'items': List _}) {
      return result;
    }
    throw const LocalAgentFailure('incompatible');
  }

  Future<void> connect() async {
    if (ready) return;
    await _perform(() async {
      await _process.connect();
      final result = await _process.request('list');
      if (_disposed) return;
      _history.clear();
      for (final item
          in (result['conversations'] as List).cast<LocalPayload>()) {
        _history[item['id'] as String] = {
          ...item,
          'updatedAt': DateTime.fromMillisecondsSinceEpoch(
            item['updatedAt'] as int,
            isUtc: true,
          ).toIso8601String(),
        };
      }
      await _recover();
      if (_disposed) return;
      await _probe(current);
      if (_disposed) return;
      ready = _process.connected;
      // Keychain denial must not make saved conversations unreadable.
      try {
        final saved = await _storage.models();
        if (!_disposed) models = saved;
      } on LocalAgentFailure catch (failure) {
        error = failure;
      }
    }, opening: true);
  }

  bool _unavailable(String id) => _history[id]?['unavailable'] == true;

  Future<LocalThread> _read(String id) async {
    if (_unavailable(id)) throw const LocalAgentFailure('storage_error');
    final data = await _process.request('get', {'conversationId': id});
    final thread = LocalThread.read(data);
    if (thread.id != id) throw const LocalAgentFailure('incompatible');
    return thread;
  }

  Future<List<LocalTurnReport>> executionHistory() async {
    if (!available) throw const LocalAgentFailure('disconnected');
    final id = current.id;
    final data = await _process.request('get', {'conversationId': id});
    if (_disposed || id != data['id']) {
      throw const LocalAgentFailure('disconnected');
    }
    return [
      for (final message in (data['messages'] as List).cast<LocalPayload>())
        if (message['role'] == 'assistant') LocalTurnReport(message),
    ];
  }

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

  void _remember(LocalThread thread, String text) {
    _history[thread.id] = {
      'id': thread.id,
      'title':
          _history[thread.id]?['title'] ??
          String.fromCharCodes(text.split('\n').first.runes.take(70)),
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    };
  }

  // Closed, saved threads can be large. Only retain the visible thread,
  // running work and unsent input. History is reopened from its original host.
  void _releaseIfIdle(LocalThread thread) {
    if (thread != current &&
        thread.persisted &&
        !thread.running &&
        thread.pending == null &&
        thread.draft.isEmpty &&
        thread.failure?.code != 'storage_error') {
      _threads.remove(thread.id);
    }
  }

  Future<void> _show(LocalThread next) async {
    if (_disposed) return;
    final previous = current;
    current = next;
    if (next != _draft) _threads[next.id] = next;
    _releaseIfIdle(previous);
    await _probe(next);
  }

  Future<void> select(String id) => _perform(() async {
    await _show(_threads[id] ?? await _read(id));
  });

  Future<void> newConversation() => _perform(() => _show(_draft));

  Future<void> _probe(LocalThread thread, {String? selected}) async {
    final path = selected ?? thread.workspace;
    if (path == null || thread.running || _disposed) return;
    final pending = thread.pending;
    final legacy = pending != null && pending.workspaceIdentity == null;
    if (selected == null && (thread.workspaceIdentity == null || legacy)) {
      return;
    }
    try {
      final result = await _process.capabilities(path);
      if (_disposed) return;
      if ((selected == null || thread.bound) &&
          thread.workspaceIdentity != null &&
          thread.workspaceIdentity != result.identity) {
        throw const LocalAgentFailure('workspace_mismatch');
      }
      // Only an explicit picker grant can upgrade a pre-v2 outbox record.
      if (selected != null) {
        if (pending != null && pending.workspaceIdentity == null) {
          final authorized = pending.authorize(result.identity);
          await _storage.stage(authorized);
          if (_disposed) return;
          thread.pending = authorized;
        }
        if (!thread.bound) thread.access = LocalAccess.read;
        thread.workspace = path;
        thread.workspaceIdentity = result.identity;
      }
      thread.workspaceFailure = null;
      thread.commandAvailable = result.execute;
      thread.textCommands = result.pipeline;
    } on LocalAgentFailure catch (failure) {
      if (!_process.connected) rethrow;
      if (thread.workspace == path) {
        thread.workspaceFailure = failure;
        thread.commandAvailable = null;
      }
      if (selected != null) rethrow;
    }
    if (thread.commandBlocked && thread.pending == null) {
      thread.access = LocalAccess.read;
    }
  }

  Future<void> delete(String id) => _perform(() async {
    if (_unavailable(id)) throw const LocalAgentFailure('storage_error');
    final thread = _threads[id];
    if (thread?.running == true) throw const LocalAgentFailure('busy');
    // Include any acknowledged operation whose initial outbox cleanup
    // failed, so deleting history cannot revive it as an unsent message.
    for (final record in await _storage.pending()) {
      if (_disposed) return;
      if (record['conversationId'] == id) {
        await _storage.confirm(LocalSubmission.read(record));
      }
    }
    if (thread?.persisted ?? true) {
      await _process.request('delete', {'conversationId': id});
    }
    if (_disposed) return;
    _threads.remove(id);
    _history.remove(id);
    if (current.id == id) await _show(_draft);
  });

  Future<void> configure(
    LocalProvider provider,
    String model,
    String secret,
  ) async {
    if (_disposed) return;
    final updated = await _storage.configure(
      provider,
      model: model,
      apiKey: secret,
    );
    if (_disposed) return;
    models = updated;
    if (error?.code == 'keychain') error = null;
    _notify();
  }

  Future<void> forget(LocalProvider provider) async {
    if (_disposed) return;
    final updated = await _storage.forget(provider);
    if (_disposed) return;
    models = updated;
    _notify();
  }

  Future<void> chooseWorkspace({Future<String?> Function()? pick}) =>
      _perform(() async {
        if (running) throw const LocalAgentFailure('busy');
        final thread = current;
        if (thread.bound && thread.workspace == null) return;
        final path =
            await (pick?.call() ??
                getDirectoryPath(
                  initialDirectory: thread.workspace,
                  confirmButtonText: thread.bound ? '重新授权' : '选择项目',
                ));
        if (_disposed || path == null) return;
        if (thread.bound && path != thread.workspace) {
          throw const LocalAgentFailure('workspace_mismatch');
        }
        if (!path.startsWith('/')) {
          throw const LocalAgentFailure('workspace_unavailable');
        }
        // macOS passes user-selected directory access to the child at launch.
        // Do not stop a process while any conversation has a running task.
        ready = false;
        await _process.disconnect(notify: false);
        await _process.connect();
        ready = _process.connected;
        await _probe(thread, selected: path);
      });

  void clearWorkspace() {
    if (!available || current.bound) return;
    current.workspace = null;
    current.workspaceIdentity = null;
    current.workspaceFailure = null;
    current.commandAvailable = null;
    current.access = LocalAccess.read;
    _notify();
  }

  void setAccess(LocalAccess access) {
    if (!available ||
        current.workspace == null ||
        current.workspaceIssue != null ||
        (access == LocalAccess.execute && current.commandAvailable != true) ||
        current.running ||
        current.pending != null) {
      return;
    }
    current.access = access;
    _notify();
  }

  bool appendFollowUp(LocalThread thread, String text) {
    if (!available ||
        current != thread ||
        thread.running ||
        thread.pending != null) {
      return false;
    }
    thread.draft = thread.draft.trim().isEmpty
        ? text
        : '${thread.draft}\n\n$text';
    _notify();
    return true;
  }

  Future<void> editPending() => _perform(() async {
    final thread = current;
    final pending = thread.pending;
    if (pending == null) return;
    await _storage.confirm(pending);
    if (_disposed) return;
    thread.pending = null;
    thread.access = LocalAccess.read;
    if (!thread.persisted && _draft.draft.isEmpty && _draft.workspace == null) {
      _history.remove(thread.id);
      _threads.remove(thread.id);
      _draft = thread;
    }
  });

  Future<void> send() => _perform(() async {
    final thread = current;
    if (_unavailable(thread.id)) throw const LocalAgentFailure('storage_error');
    if (thread.running || thread.draft.trim().isEmpty) return;
    if (thread.pending case final pending?
        when thread.messages.any(
          (message) =>
              message.user && message.operationId == pending.operationId,
        )) {
      throw const LocalAgentFailure('operation_conflict');
    }
    if (thread.workspaceIssue case final issue?) throw issue;
    if (thread.commandBlocked) {
      throw const LocalAgentFailure('command_unavailable');
    }
    if (thread.draft.trim().length > 65536) {
      throw const LocalAgentFailure('too_long');
    }
    final submission =
        thread.pending ??
        LocalSubmission(
          conversationId: thread.id,
          operationId: const Uuid().v4(),
          content: thread.draft.trim(),
          workspace: thread.workspace,
          workspaceIdentity: thread.workspaceIdentity,
          access: thread.workspace == null ? LocalAccess.read : thread.access,
          provider: models.selected,
          model: models.model ?? (throw const LocalAgentFailure('missing_key')),
        );
    final key = await _storage.apiKey(submission.provider);
    if (_disposed) return;
    await _storage.stage(submission);
    if (_disposed) return;
    _threads[thread.id] = thread;
    thread.begin(submission);
    _remember(thread, submission.content);
    _notify();
    try {
      final result = await _process.request('send', submission.request(key));
      if (_disposed) return;
      thread.persisted = true;
      if (thread.running) thread.taskId ??= result['taskId'] as String;
      if (_draft == thread) _draft = LocalThread.draft();
    } catch (failure) {
      // Retain the operation. A broken connection requires a fresh list/get
      // before the user can retry, even if the IPC receipt alone was lost.
      if (_disposed) return;
      thread.finish(null);
      thread.messages.removeWhere(
        (m) => m.operationId == submission.operationId,
      );
      thread.recover(submission);
      if (_draft == thread) _draft = LocalThread.draft();
      if (!_process.connected ||
          failure is! LocalAgentFailure ||
          failure.code == 'incompatible') {
        unawaited(_process.disconnect());
        ready = false;
      }
      rethrow;
    }
    await _confirmAccepted(submission);
  });

  Future<void> cancel({String? operationId}) => _perform(() async {
    final thread = current;
    if (!thread.running ||
        thread.stopping ||
        (operationId != null && thread.operationId != operationId)) {
      return;
    }
    await _process.request('cancel', {'conversationId': thread.id});
    if (_disposed || !thread.running) return;
    thread.stopping = true;
    thread.approval = null;
  });

  Future<void> stopChild(LocalChildReport child) => _perform(() async {
    final thread = current;
    if (!thread.running || thread.children[child.id]?.running != true) return;
    await _process.request('cancelChild', {
      'conversationId': thread.id,
      'taskId': thread.taskId,
      'childId': child.id,
    });
  });

  Future<void> decide(LocalApproval approval, bool approved) => _perform(
    () async {
      final thread = current;
      if (thread.approval != approval) return;
      try {
        await _process.request('decide', {
          'conversationId': thread.id,
          'approvalId': approval.id,
          'approved': approved,
        });
      } on LocalAgentFailure catch (failure) {
        if (failure.code == 'approval_expired' && thread.approval == approval) {
          thread.approval = null;
        }
        rethrow;
      }
      if (thread.approval == approval) thread.approval = null;
    },
  );

  void _onEvent(LocalPayload event) {
    if (_disposed) return;
    if (event['event'] == 'disconnected') {
      ready = false;
      error = LocalAgentFailure(event['code'] as String);
      for (final thread in _threads.values.where((item) => item.running)) {
        thread.finish(null);
      }
      _notify();
      return;
    }
    final thread = _threads[event['conversationId']];
    if (thread == null) return;
    try {
      if (thread.apply(event)) {
        _releaseIfIdle(thread);
        _notify();
      }
    } catch (_) {
      unawaited(_process.disconnect());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ready = false;
    _process.dispose();
    unawaited(_subscription.cancel());
    _history.clear();
    _threads.clear();
    current = _draft = LocalThread.draft();
    models = const LocalModels();
    notifyListeners();
    super.dispose();
  }
}
