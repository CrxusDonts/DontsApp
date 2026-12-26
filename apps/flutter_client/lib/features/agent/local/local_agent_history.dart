part of 'local_agent_controller.dart';

typedef LocalExecutionPage = ({
  List<LocalTurnReport> turns,
  String? beforeOperationId,
});

extension LocalAgentHistory on LocalAgentController {
  Future<LocalPayload> _get(String id, {LocalSubmission? pending}) async {
    if (_unavailable(id)) throw const LocalAgentFailure('storage_error');
    final data = await _process.request('get', {
      'conversationId': id,
      if (pending != null) ...{
        'pendingOperationId': pending.operationId,
        'pendingText': pending.content,
      },
    });
    if (data['id'] != id || pending != null && data['accepted'] is! bool) {
      throw const LocalAgentFailure('incompatible');
    }
    return data;
  }

  Future<LocalThread> _read(String id) async =>
      LocalThread.read(await _get(id));

  Future<LocalPayload> _earlier(String id, String cursor) async {
    final page = await _process.request('history', {
      'conversationId': id,
      'beforeOperationId': cursor,
    });
    if (page['beforeOperationId'] == cursor || page['messages'] is! List) {
      throw const LocalAgentFailure('incompatible');
    }
    return page;
  }

  // Scrolling does not reserve the composer or block approvals. In-flight
  // results belong to the exact thread object and cursor that requested them.
  Future<void> loadEarlier(LocalThread thread) async {
    final cursor = thread.beforeOperationId;
    if (_disposed ||
        !ready ||
        current != thread ||
        cursor == null ||
        thread.loadingEarlier) {
      return;
    }
    thread.loadingEarlier = true;
    thread.historyFailed = false;
    _notify();
    try {
      final data = await _earlier(thread.id, cursor);
      if (!_disposed &&
          current == thread &&
          thread.beforeOperationId == cursor) {
        thread.prepend(data);
      }
    } catch (_) {
      if (!_disposed && current == thread) thread.historyFailed = true;
    } finally {
      thread.loadingEarlier = false;
      if (current == thread) _notify();
    }
  }

  Future<LocalExecutionPage> executionHistory({
    String? beforeOperationId,
  }) async {
    if (_disposed || !ready) throw const LocalAgentFailure('disconnected');
    final thread = current;
    final data = beforeOperationId == null
        ? await _get(thread.id)
        : await _earlier(thread.id, beforeOperationId);
    if (_disposed || current != thread) {
      throw const LocalAgentFailure('disconnected');
    }
    final messages = (data['messages'] as List).cast<LocalPayload>();
    return (
      turns: [
        for (final message in messages)
          if (message['role'] == 'assistant') LocalTurnReport(message),
      ],
      beforeOperationId: data['beforeOperationId'] as String?,
    );
  }

  bool get canRequestCompact =>
      available &&
      current.persisted &&
      current.pending == null &&
      !current.hasWork &&
      current.workspaceIssue == null;

  bool get canCompact =>
      canRequestCompact && current.contextUsage?['canCompact'] != false;

  Future<({int turns, int chars})?> compact({
    String? instruction,
    String? command,
  }) async {
    if (!canCompact) return null;
    final thread = current;
    final operation = const Uuid().v4();
    ({int turns, int chars})? result;
    compacting = true;
    await _perform(() async {
      try {
        final model =
            models.model ?? (throw const LocalAgentFailure('missing_key'));
        final credentials = await _storage.resumeCredentials(
          models.selected,
          model,
        );
        if (_disposed || current != thread) return;
        models = credentials.models;
        final authorization =
            credentials.authorization ??
            (throw const LocalAgentFailure('missing_key'));
        final reply = await _process.request('compact', {
          'conversationId': thread.id,
          'operationId': operation,
          ...authorization,
          'workspace': ?thread.workspace,
          'workspaceIdentity': ?thread.workspaceIdentity,
          'instruction': ?instruction,
        });
        if (_disposed || current != thread) return;
        if (reply
            case {
              'operationId': final String id,
              'compactedTurns': final int count,
              'summaryChars': final int chars,
            }
            when id == operation && count > 0 && chars > 0) {
          thread.contextUsage = reply['contextUsage'] as LocalPayload?;
          if (command != null && thread.draft == command) thread.draft = '';
          result = (turns: count, chars: chars);
        } else {
          throw const LocalAgentFailure('incompatible');
        }
      } finally {
        compacting = false;
      }
    });
    return result;
  }
}
