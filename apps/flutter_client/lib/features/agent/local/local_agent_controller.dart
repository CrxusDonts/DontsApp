import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../agent_goal_operation.dart';
import 'local_agent_process.dart';
import 'local_agent_report.dart';
import 'local_agent_storage.dart';
import 'local_agent_thread.dart';

part 'local_agent_recovery.dart';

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
  LocalMcpSettings get mcpSettings => _storage;
  LocalMcpConnection? _mcp;
  LocalMcpConnection? get mcp => _mcp;
  String? _selectedMcp;

  bool get mcpChanged =>
      current.pending?.mcpRevision != null &&
      current.pending!.mcpRevision != _mcp?.revision;
  bool get mcpSelected =>
      _mcp != null &&
      (current.pending?.mcpRevision ?? _selectedMcp) == _mcp!.revision;

  void updateMcp(LocalMcpConnection? saved) {
    if (_disposed) return;
    _mcp = saved;
    _selectedMcp = null;
    _notify();
  }

  void setMcpSelected(bool selected) {
    if (!available || current.running || current.pending != null) return;
    _selectedMcp = selected ? _mcp?.revision : null;
    _notify();
  }

  LocalAgentFailure? error;
  bool _disposed = false;
  bool busy = false;
  bool ready = false;
  bool get available => ready && !_disposed && !busy;
  bool get closed => _disposed;
  bool get running => _threads.values.any((thread) => thread.usingHost);
  bool get awaitingApproval =>
      _threads.values.any((thread) => thread.approval != null);

  List<LocalPayload> get conversations => [
    for (final entry in _history.entries)
      {
        ...entry.value,
        if (_threads[entry.key] case final thread? when thread.hasWork)
          'attention': [
            {
              'kind': thread.approval != null ? 'approval' : 'task',
              'taskId':
                  thread.taskId ?? thread.children.values.firstOrNull?.taskId,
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
      if (error?.code == 'mcp_changed') {
        // A second window may have replaced the connection while this draft
        // was open. Never carry its selection over to the new endpoint.
        _selectedMcp = null;
        _mcp = null;
        try {
          final saved = await _storage.mcp();
          if (!_disposed) _mcp = saved;
        } on LocalAgentFailure {
          // Keep the original error and let the user reopen settings.
        }
      }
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
      if (_disposed) return;
      _selectedMcp = null;
      _mcp = null;
      try {
        final connection = await _storage.mcp();
        if (!_disposed) _mcp = connection;
      } on LocalAgentFailure catch (failure) {
        error ??= failure;
      }
      await _resumeIfReady(current);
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
    final messages = (data['messages'] as List).cast<LocalPayload>();
    final turns = {
      for (final message in messages)
        if (message['role'] == 'user') message['operationId'],
    };
    return [
      for (final message in messages)
        if (message['role'] == 'assistant' &&
            turns.contains(message['operationId']))
          LocalTurnReport(message),
    ];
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
        !thread.hasWork &&
        thread.pending == null &&
        thread.draft.isEmpty &&
        thread.failure?.code != 'storage_error') {
      _threads.remove(thread.id);
    }
  }

  Future<void> _show(LocalThread next) async {
    if (_disposed) return;
    final previous = current;
    _selectedMcp = null;
    current = next;
    if (next != _draft) _threads[next.id] = next;
    _releaseIfIdle(previous);
    await _probe(next);
    await _resumeIfReady(next);
  }

  Future<void> select(String id) => _perform(() async {
    await _show(_threads[id] ?? await _read(id));
  });

  Future<void> newConversation() => _perform(() => _show(_draft));

  Future<void> _probe(LocalThread thread, {String? selected}) async {
    final path = selected ?? thread.workspace;
    if (path == null ||
        (thread.running && thread.resumeTarget == null) ||
        _disposed) {
      return;
    }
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
      thread.commandAvailable = result.mode == 'shell';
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
    if (thread?.hasWork == true) throw const LocalAgentFailure('busy');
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
    if (current.resumeTarget != null) await resume();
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
        await _resumeIfReady(thread);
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
    _selectedMcp = null;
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
    if (mcpChanged) throw const LocalAgentFailure('mcp_changed');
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
          mcpRevision: _selectedMcp,
          commandMode: thread.access == LocalAccess.execute ? 'shell' : null,
          access: thread.workspace == null ? LocalAccess.read : thread.access,
          provider: models.selected,
          model: models.model ?? (throw const LocalAgentFailure('missing_key')),
        );
    final payload = await _storage.request(submission);
    if (_disposed) return;
    await _storage.stage(submission);
    if (_disposed) return;
    _threads[thread.id] = thread;
    _selectedMcp = null;
    thread.begin(submission);
    _remember(thread, submission.content);
    _notify();
    try {
      if (submission.mcpRevision case final revision?) {
        final currentConnection = await _storage.mcp();
        if (_disposed) return;
        if (_mcp?.revision != revision ||
            currentConnection?.revision != revision) {
          throw const LocalAgentFailure('mcp_changed');
        }
      }
      final result = await _process.request('send', payload);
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

  Future<void> decide(LocalApproval approval, bool approved) => _perform(
    () async {
      final thread = current;
      if (thread.approval != approval) return;
      if (approved && !thread.canApprove(approval)) {
        throw const LocalAgentFailure('command_unavailable');
      }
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
      _selectedMcp = null;
      ready = false;
      error = LocalAgentFailure(event['code'] as String);
      for (final thread in _threads.values.where((item) => item.running)) {
        thread.finish(null);
      }
      _notify();
      return;
    }
    final id = event['conversationId'];
    final thread = _threads[id];
    try {
      if (thread != null && !thread.apply(event)) return;
      if (_history[id] case final LocalPayload entry
          when event['event'] == 'report') {
        entry['updatedAt'] = DateTime.now().toUtc().toIso8601String();
      } else if (thread == null) {
        return;
      }
      if (thread != null) _releaseIfIdle(thread);
      _notify();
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
    _selectedMcp = null;
    _mcp = null;
    notifyListeners();
    super.dispose();
  }
}
