import 'package:uuid/uuid.dart';

import 'local_agent_live_execution.dart';
import 'local_agent_models.dart';
import 'local_agent_process.dart';
import 'local_agent_report.dart';
import 'local_agent_storage.dart';

class LocalMessage {
  LocalMessage(
    this.user,
    String text,
    this.operationId, {
    this.taskId,
    this.completed = false,
    this.report,
  }) : content = StringBuffer(text);

  final bool user;
  bool completed;
  final StringBuffer content;
  final String operationId;
  final String? taskId;
  LocalTurnReport? report;
  String get text => content.toString();
}

class LocalApproval {
  LocalApproval(LocalPayload data)
    : id = data['approvalId'] as String,
      tool = data['tool'] as String,
      commandMode = data['commandMode'] as String?,
      shellAccess = LocalShellAccess.read(data, data['commandMode']),
      path = data['path'] as String?,
      preview = data['preview'] as String;

  final String id;
  final String tool;
  final String? commandMode;
  final LocalShellAccess shellAccess;
  bool get gitRead => shellAccess == LocalShellAccess.git;
  String? get runtime => shellAccess.runtime;
  final String? path;
  final String preview;
}

typedef LocalResumeTarget = ({LocalModel model, bool requiresMcp});

class LocalThread {
  LocalThread.draft() : id = const Uuid().v4();
  LocalThread.pending(LocalSubmission value) : id = value.conversationId {
    recover(value);
  }
  LocalThread.read(LocalPayload data) : id = data['id'] as String {
    persisted = true;
    workspace = data['workspace'] as String?;
    workspaceIdentity = data['workspaceIdentity'] as String?;
    if (workspace != null && (workspaceIdentity?.isEmpty ?? true)) {
      throw const LocalAgentFailure('incompatible');
    }
    if (data['model'] case final value?) model = readLocalModel(value);
    resumeTarget = _readResumeTarget(data);
    final history = (data['messages'] as List).cast<LocalPayload>();
    contextUsage = data['contextUsage'] as LocalPayload?;
    beforeOperationId = data['beforeOperationId'] as String?;
    messages.addAll(_messages(history));
    switch (data['status']) {
      case 'running':
      case 'awaiting_approval':
        taskId = data['taskId'] as String;
        operationId = data['operationId'] as String;
        waking = data['waking'] == true;
        if (waking) {
          _answer();
        } else if (!messages.any(
          (m) => m.user && m.operationId == operationId,
        )) {
          throw const LocalAgentFailure('incompatible');
        }
        // An unbound conversation can announce a pending approval but may
        // not restore its preview from the pre-authorization snapshot.
        _waitingForApproval = data['status'] == 'awaiting_approval';
        if (data['approval'] case final LocalPayload value
            when resumeTarget == null && _waitingForApproval) {
          _receiveApproval(value);
        }
        // Approval is not its own proof of authorization. The task supplies
        // its frozen mode even before the first assistant token arrives.
        _activeMode = data['commandMode'] as String?;
        live.restore(data, _activeMode);
      case 'interrupted':
        failure = const LocalAgentFailure('interrupted');
      case 'unknown':
        failure = const LocalAgentFailure('outcome_unknown');
      case 'idle':
        if (data['messages'] case [..., final LocalPayload last]) {
          failure = switch (last['status']) {
            'cancelled' => const LocalAgentFailure('cancelled'),
            'failed' => LocalAgentFailure(
              last['code'] as String? ?? 'internal_error',
            ),
            _ => null,
          };
        }
      default:
        throw const LocalAgentFailure('incompatible');
    }
    if (!running && history.lastOrNull?['role'] == 'assistant') {
      _latest = messages.lastOrNull?.report ?? LocalTurnReport(history.last);
    }
    // Detached jobs can belong to earlier turns, including when the main
    // conversation is idle. Each control must keep its original parent ID.
    for (final item in (data['children'] as List).cast<LocalPayload>()) {
      final child = LocalChildReport(item, item['operationId'] as String);
      if (child.active) {
        children[child.id] = child;
      }
    }
    if (resumeTarget != null) {
      _suspended.addAll([
        ?taskId,
        for (final child in children.values) child.taskId,
      ]);
    }
  }

  static LocalResumeTarget? _readResumeTarget(LocalPayload data) {
    if (data['resumable'] != true) return null;
    return (
      model: readLocalModel(data['resumeModel']),
      requiresMcp: data['requiresMcp'] as bool,
    );
  }

  final String id;
  final messages = <LocalMessage>[];
  LocalPayload? contextUsage;
  String? compactionOperation;
  LocalAgentFailure? compactionFailure;
  bool get compacting => compactionOperation != null;
  String? beforeOperationId;
  int earlierMessageCount = 0;
  bool loadingEarlier = false;
  bool historyFailed = false;

  static Iterable<LocalMessage> _messages(
    Iterable<LocalPayload> history, [
    Iterable<LocalMessage> known = const [],
  ]) sync* {
    final seen = {
      for (final message in known) (message.operationId, message.user),
    };
    for (final message in history) {
      final operation = message['operationId'] as String;
      final user = message['role'] == 'user';
      if (!seen.add((operation, user))) continue;
      final report =
          !user &&
              message['access'] is String &&
              message['steps'] is List &&
              message['effects'] is List &&
              message['children'] is List
          ? LocalTurnReport(message)
          : null;
      yield LocalMessage(
        user,
        message['text'] as String,
        operation,
        taskId: message['taskId'] as String?,
        completed: !user && message['status'] == 'completed',
        report: report,
      );
    }
  }

  void prepend(LocalPayload page) {
    final next = page['beforeOperationId'] as String?;
    final earlier = _messages(
      (page['messages'] as List).cast<LocalPayload>(),
      messages,
    ).toList();
    if (next != null &&
        (earlier.isEmpty || next != earlier.first.operationId)) {
      throw const LocalAgentFailure('incompatible');
    }
    messages.insertAll(0, earlier);
    earlierMessageCount += earlier.length;
    beforeOperationId = next;
  }

  // A reconnect refreshes the newest page, including any partial answer.
  // Retain only the contiguous older prefix of this same conversation.
  void restoreEarlier(LocalThread previous) {
    if (beforeOperationId == null || id != previous.id) return;
    final first = previous.messages.indexWhere(
      (m) => m.operationId == beforeOperationId,
    );
    if (first < 0) return;
    messages.insertAll(0, previous.messages.take(first));
    beforeOperationId = previous.beforeOperationId;
    earlierMessageCount = previous.earlierMessageCount;
  }

  bool persisted = false;
  bool stopping = false;
  String? workspace;
  String? workspaceIdentity;
  LocalAgentFailure? workspaceFailure;

  LocalAgentFailure? get workspaceIssue {
    if (pending?.validWorkspace == false) {
      return const LocalAgentFailure('unverified_submission');
    }
    if (workspace == null) return null;
    if (workspaceIdentity == null) {
      return const LocalAgentFailure('workspace_reauthorize');
    }
    if (pending != null && pending!.workspaceIdentity != workspaceIdentity) {
      return const LocalAgentFailure('workspace_mismatch');
    }
    return workspaceFailure;
  }

  String draft = '';
  LocalAccess access = LocalAccess.read;
  bool? commandAvailable;
  bool get commandBlocked =>
      pending?.validMode == false ||
      access == LocalAccess.execute && commandAvailable != true;
  String? operationId;
  String? taskId;
  final live = LocalLiveExecution();
  String? get activity => live.activity;
  List<LocalToolResult> get liveSteps => live.steps;
  List<LocalToolResult> get liveEffects => live.effects;
  StringBuffer get liveThinking => live.thinking;
  bool get liveThinkingActive => live.thinkingActive;
  int? get elapsedMillis => live.elapsedMillis;
  bool get isAutoCompacting => live.isAutoCompacting(running);
  List<LocalToolResult> get liveCompletedCompactions =>
      live.completedCompactions;

  final children = <String, LocalChildReport>{};
  bool waking = false;
  // Retain task IDs until the host validates all groups or confirms a stop.
  final _suspended = <String>{};
  LocalResumeTarget? resumeTarget;
  LocalModel? model;
  bool suspended(String? task) => _suspended.contains(task);
  bool canStop(LocalChildReport child) =>
      child.running || (child.reporting && suspended(child.taskId));

  // One task can be woken more than once. The child's owner is authoritative
  // even when the originating turn is outside the loaded history window.
  String? batchOperation(String parent) {
    if (parent == taskId) return null;
    return children.values
        .where((child) => child.taskId == parent && child.active)
        .firstOrNull
        ?.operationId;
  }

  void acceptResume(LocalPayload receipt, {String? cancelled}) {
    final next = _readResumeTarget(receipt);
    final ids = receipt['taskIds'];
    // Stopping a paused task may leave the current model group waiting,
    // move to a different group, or release all previously bound workers.
    _suspended.retainAll({
      ?taskId,
      for (final child in children.values)
        if (child.active) child.taskId,
    });
    if (next != null &&
        ids == null &&
        (cancelled != null || next != resumeTarget || next.requiresMcp)) {
      // Another suspended task may have used a different account version.
      resumeTarget = next;
      return;
    }
    if (next != null ||
        ids is! List ||
        ids.any((id) => id is! String || id.isEmpty) ||
        _suspended.any((id) => id != cancelled && !ids.contains(id))) {
      throw const LocalAgentFailure('incompatible');
    }
    _suspended.clear();
    resumeTarget = null;
  }

  bool get hasWork =>
      compacting ||
      resumeTarget != null ||
      running ||
      children.values.any((item) => item.active);
  bool get usingHost =>
      compacting ||
      (running && !suspended(taskId)) ||
      children.values.any((child) => child.active && !suspended(child.taskId));
  bool _waitingForApproval = false;
  bool get awaitingApproval => _waitingForApproval;
  LocalPayload? get attention {
    if (!hasWork) return null;
    return {
      'kind': awaitingApproval ? 'approval' : 'task',
      'taskId':
          taskId ?? children.values.where((c) => c.active).firstOrNull?.taskId,
      'status': resumeTarget == null ? 'running' : 'resumable',
    };
  }

  LocalApproval? _approval;
  // The host can emit the restored preview before acknowledging resume.
  // It becomes available for both inspection and decisions only on binding.
  LocalApproval? get approval => suspended(taskId) ? null : _approval;
  String? _activeMode;

  void _receiveApproval(LocalPayload data) {
    final next = LocalApproval(data);
    if (next.preview.trim().isEmpty || next.id.isEmpty) {
      throw const LocalAgentFailure('incompatible');
    }
    _waitingForApproval = true;
    _approval = next;
  }

  void clearApproval() {
    _waitingForApproval = false;
    _approval = null;
  }

  bool canApprove(LocalApproval request) =>
      approval == request &&
      !stopping &&
      request.shellAccess != LocalShellAccess.invalid &&
      (request.tool != 'execute' ||
          (workspace != null &&
              workspaceIssue == null &&
              commandAvailable != false &&
              _activeMode == 'shell' &&
              request.commandMode == _activeMode));

  LocalSubmission? pending;
  LocalAgentFailure? failure;
  LocalTurnReport? _latest;
  LocalTurnReport? get latest {
    if (running ||
        pending != null ||
        messages.isEmpty ||
        messages.last.user ||
        messages.last.operationId != _latest?.operationId) {
      return null;
    }
    return _latest;
  }

  bool get running => operationId != null;
  bool get canEditDraft => !compacting && !running && pending == null;
  // Bound workers can continue alongside the next turn. Suspended work
  // must first be resumed or cancelled before the host accepts a new send.
  bool get canStartTurn => !compacting && !running && resumeTarget == null;
  bool get bound => persisted || pending != null;

  void recover(LocalSubmission value) {
    if (persisted && workspace != value.workspace) {
      throw const LocalAgentFailure('workspace_mismatch');
    }
    pending = value;
    model = value.model;
    draft = value.content;
    workspace = value.workspace;
    if (!persisted) workspaceIdentity = value.workspaceIdentity;
    access = value.access;
  }

  void begin(LocalSubmission submission) {
    operationId = submission.operationId;
    model = submission.model;
    compactionFailure = null;
    _activeMode = submission.commandMode;
    _latest = null;
    children.removeWhere((_, child) => !child.active);
    taskId = null;
    live.start();
    failure = null;
    clearApproval();
    pending = null;
    draft = '';
    messages.add(
      LocalMessage(true, submission.content, submission.operationId),
    );
  }

  void finish(LocalAgentFailure? error) {
    // A completed or interrupted turn never arms a later follow-up for
    // writes. An unacknowledged operation restores its own frozen scope.
    if (!waking) access = LocalAccess.read;
    waking = false;
    stopping = false;
    failure = error;
    live.clear();
    children.removeWhere((_, child) => !child.active);
    clearApproval();
    taskId = null;
    operationId = null;
    _activeMode = null;
  }

  bool _child(LocalChildReport next, String parent, bool ownTurn) {
    final previous = children[next.id];
    if (next.taskId != parent ||
        (previous == null && !ownTurn) ||
        (previous != null &&
            (previous.taskId != parent ||
                previous.operationId != next.operationId ||
                !previous.active ||
                (previous.reporting && next.running)))) {
      return false;
    }
    if (next.active || ownTurn) {
      children[next.id] = next;
    } else {
      children.remove(next.id);
    }
    _latest?.updateChild(next);
    return true;
  }

  LocalMessage _answer() {
    if (messages.lastOrNull?.operationId != operationId || messages.last.user) {
      messages.add(LocalMessage(false, '', operationId!, taskId: taskId));
    }
    return messages.last;
  }

  // The host serializes accepted user turns and background continuations.
  // A wake may beat an optimistic send whose acceptance is still in flight.
  bool _wake(LocalPayload event) {
    final id = event['operationId'] as String;
    if (id.isEmpty || messages.any((message) => message.operationId == id)) {
      return false;
    }
    if (running) {
      if (taskId != null || !messages.last.user) return false;
      messages.removeLast();
    }
    taskId = event['taskId'] as String;
    operationId = id;
    waking = true;
    _activeMode = event['commandMode'] as String?;
    _latest = null;
    failure = null;
    live.start();
    _answer();
    return true;
  }

  bool apply(LocalPayload event) {
    if (event['event'] == 'wake') return _wake(event);
    if (event['event'] == 'child') {
      final parent = event['taskId'] as String;
      final ownTurn =
          running &&
          event['operationId'] == operationId &&
          (taskId == null || parent == taskId);
      if (ownTurn) taskId ??= parent;
      return _child(
        LocalChildReport(
          event['child'] as LocalPayload,
          event['operationId'] as String,
        ),
        parent,
        ownTurn,
      );
    }
    if (!running ||
        event['operationId'] != operationId ||
        (taskId != null && event['taskId'] != taskId)) {
      return false;
    }
    taskId = event['taskId'] as String;
    switch (event['event']) {
      case 'activity':
        live.onActivity(event['action'] as String);
      case 'thinking':
        if (event['text'] case final String chunk) live.onThinking(chunk);
      case 'step':
        live.onStep(event);
      case 'effect':
        if (event['effect'] case final LocalPayload raw) {
          live.onEffect(raw, _activeMode);
        }
      case 'delta':
      case 'reset':
        final content = _answer().content;
        if (event['event'] == 'reset') content.clear();
        content.write(event['text'] as String);
        live.onAnswerDelta();
      case 'approval':
        if (stopping) return false;
        live.onApproval(event, _activeMode);
        _receiveApproval(event);
      case 'done':
        contextUsage = event['contextUsage'] as LocalPayload?;
        final thinkingText = liveThinking.toString().trim();
        final report = LocalTurnReport(
          event,
          thinkingSummary: thinkingText.isEmpty ? null : thinkingText,
        );
        for (final child in report.children) {
          _child(child, taskId!, true);
        }
        _latest = report;
        final answer = _answer();
        answer.content
          ..clear()
          ..write(event['text'] as String);
        answer.completed = event['status'] == 'completed';
        answer.report = report;
        finish(switch (event['status']) {
          'completed' => null,
          'cancelled' => const LocalAgentFailure('cancelled'),
          'unknown' => const LocalAgentFailure('outcome_unknown'),
          _ => LocalAgentFailure(event['code'] as String? ?? 'internal_error'),
        });
      default:
        return false;
    }
    return true;
  }
}
