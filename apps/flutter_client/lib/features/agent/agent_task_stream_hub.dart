import 'package:flutter/foundation.dart';

import 'agent_protocol.dart';

typedef AgentTaskStreamState = ({
  String? currentMessageId,
  String currentText,
  String thinkingSummary,
  String? currentAction,
  String? lastLiveActivityKind,
});

AgentTaskStreamState agentTaskStreamStateFrom(Map<String, dynamic>? task) {
  if (task == null) {
    return (
      currentMessageId: null,
      currentText: '',
      thinkingSummary: '',
      currentAction: null,
      lastLiveActivityKind: null,
    );
  }
  return (
    currentMessageId: task['currentMessageId'] as String?,
    currentText: task['currentText'] as String? ?? '',
    thinkingSummary: task['thinkingSummary'] as String? ?? '',
    currentAction: task['currentAction'] as String?,
    lastLiveActivityKind: task['lastLiveActivityKind'] as String?,
  );
}

class _TrackedTaskStreamNotifier extends ValueNotifier<AgentTaskStreamState> {
  _TrackedTaskStreamNotifier(super.value);

  bool get isObserved => hasListeners;
}

class AgentTaskStreamHub {
  final _taskStreams = <String, _TrackedTaskStreamNotifier>{};
  String? _conversationId;
  Map<String, int>? _positions;

  void _selectConversation(AgentSnapshot? snapshot) {
    final id = snapshot?.conversation['id'] as String?;
    if (_conversationId == id) return;
    _conversationId = id;
    _positions = null;
    // Outgoing widgets can still be mounted during selection changes.
    // Disconnect them before publishing any data from the new conversation.
    final retired = _taskStreams.values.toList(growable: false);
    _taskStreams.clear();
    for (final notifier in retired) {
      notifier.value = agentTaskStreamStateFrom(null);
    }
  }

  // A structural snapshot can reorder tasks. Token deltas only replace the
  // contents of existing rows, so keep positions without retaining payloads.
  AgentTaskStreamState _read(String taskId, AgentSnapshot? snapshot) {
    final tasks = snapshot?.tasks ?? const <Map<String, dynamic>>[];
    final positions = _positions ??= {
      for (final (index, task) in tasks.indexed)
        if (task['id'] case final String id) id: index,
    };
    final index = positions[taskId];
    return agentTaskStreamStateFrom(index == null ? null : tasks[index]);
  }

  ValueListenable<AgentTaskStreamState> listenableFor(
    String taskId,
    AgentSnapshot? snapshot,
  ) {
    _selectConversation(snapshot);
    return _taskStreams.putIfAbsent(
      taskId,
      () => _TrackedTaskStreamNotifier(_read(taskId, snapshot)),
    );
  }

  void sync(AgentSnapshot? snapshot, {Iterable<String>? onlyTaskIds}) {
    _selectConversation(snapshot);
    if (onlyTaskIds == null) _positions = null;
    if (_taskStreams.isEmpty) return;
    final ids = onlyTaskIds ?? _taskStreams.keys.toList(growable: false);
    for (final taskId in ids) {
      final notifier = _taskStreams[taskId];
      if (notifier == null) continue;
      if (!notifier.isObserved) {
        _taskStreams.remove(taskId);
        notifier.value = agentTaskStreamStateFrom(null);
        continue;
      }
      notifier.value = _read(taskId, snapshot);
    }
  }

  bool needsFallbackNotify(Set<String> taskIds) {
    for (final taskId in taskIds) {
      final notifier = _taskStreams[taskId];
      if (notifier == null || !notifier.isObserved) {
        return true;
      }
    }
    return false;
  }

  void dispose() {
    for (final notifier in _taskStreams.values) {
      notifier.dispose();
    }
    _taskStreams.clear();
    _positions = null;
    _conversationId = null;
  }
}
