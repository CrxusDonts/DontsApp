import 'package:uuid/uuid.dart';

import 'local_agent_process.dart';
import 'local_agent_report.dart';
import 'local_agent_storage.dart';

class LocalMessage {
  LocalMessage(
    this.user,
    String text,
    this.operationId, {
    this.completed = false,
    this.report = false,
  }) : content = StringBuffer(text);

  final bool user;
  final bool report;
  bool completed;
  final StringBuffer content;
  final String operationId;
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

typedef LocalResumeTarget = ({LocalProvider provider, String model});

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
    resumeTarget = _readResumeTarget(data);
    final users = <String>{};
    for (final message in (data['messages'] as List).cast<LocalPayload>()) {
      final operation = message['operationId'] as String;
      final user = message['role'] == 'user';
      if (user) users.add(operation);
      final report = !user && !users.contains(operation);
      if (report && !_reports.add(operation)) continue;
      messages.add(
        LocalMessage(
          user,
          message['text'] as String,
          operation,
          report: report,
          completed:
              message['role'] == 'assistant' &&
              message['status'] == 'completed',
        ),
      );
    }
    if (data['messages'] case [..., final LocalPayload last]
        when last['role'] == 'assistant' &&
            data['status'] != 'running' &&
            data['status'] != 'awaiting_approval' &&
            messages.length >= 2 &&
            messages[messages.length - 2].user &&
            messages[messages.length - 2].operationId == last['operationId']) {
      _latest = LocalTurnReport(last);
    }
    switch (data['status']) {
      case 'running':
      case 'awaiting_approval':
        taskId = data['taskId'] as String;
        final userIndex = messages.lastIndexWhere((message) => message.user);
        if (userIndex < 0) throw const LocalAgentFailure('incompatible');
        operationId = messages[userIndex].operationId;
        // Keep a restarted stream contiguous, just like live report events.
        _deferred.addAll(
          messages.skip(userIndex + 1).where((message) => message.report),
        );
        messages.removeWhere(_deferred.contains);
        if (data['approval'] case final LocalPayload value) {
          approval = LocalApproval(value);
        }
        // Approval is not its own proof of authorization. The task supplies
        // its frozen mode even before the first assistant token arrives.
        _activeMode = data['commandMode'] as String?;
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
    // Detached jobs can belong to earlier turns, including when the main
    // conversation is idle. Each control must keep its original parent ID.
    for (final item
        in (data['children'] as List? ?? const []).cast<LocalPayload>()) {
      final child = LocalChildReport(item, parent: taskId);
      if (child.active) {
        if (child.taskId == null) throw const LocalAgentFailure('incompatible');
        children[child.id] = child;
      }
    }
    if (resumeTarget != null) {
      _suspended.addAll([
        ?taskId,
        for (final child in children.values) child.taskId!,
      ]);
    }
  }

  static LocalResumeTarget? _readResumeTarget(LocalPayload data) {
    if (data['resumable'] != true) return null;
    final provider = LocalProvider.values.asNameMap()[data['provider']];
    final model = data['model'];
    if (provider == null || model is! String || model.trim().isEmpty) {
      throw const LocalAgentFailure('incompatible');
    }
    return (provider: provider, model: model);
  }

  final String id;
  final messages = <LocalMessage>[];
  bool persisted = false;
  bool stopping = false;
  String? workspace;
  String? workspaceIdentity;
  LocalAgentFailure? workspaceFailure;

  LocalAgentFailure? get workspaceIssue {
    if (workspace == null) return null;
    if (workspaceIdentity == null ||
        (pending != null && pending!.workspaceIdentity == null)) {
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
      access == LocalAccess.execute &&
      (commandAvailable != true ||
          (pending != null && pending!.commandMode != 'shell'));
  String? operationId;
  String? taskId;
  String? activity;
  final children = <String, LocalChildReport>{};
  final _reports = <String>{};
  final _deferred = <LocalMessage>[];
  // Retain the original task IDs until the host validates every model group.
  // A new turn started while waiting is independent of the suspended tasks.
  final _suspended = <String>{};
  LocalResumeTarget? resumeTarget;
  bool suspended(String? task) => _suspended.contains(task);
  void acceptResume(LocalPayload receipt) {
    final next = _readResumeTarget(receipt);
    final ids = receipt['taskIds'];
    if (next != null && ids == null && next != resumeTarget) {
      // The next provider/model must be selected explicitly before its key is read.
      resumeTarget = next;
      return;
    }
    if (next != null ||
        ids is! List ||
        ids.any((id) => id is! String || id.isEmpty) ||
        !_suspended.every(ids.contains)) {
      throw const LocalAgentFailure('incompatible');
    }
    _suspended.clear();
    resumeTarget = null;
  }

  bool get hasWork =>
      resumeTarget != null ||
      running ||
      children.values.any((item) => item.active);
  bool get usingHost =>
      (running && !suspended(taskId)) ||
      children.values.any((child) => child.active && !suspended(child.taskId));
  LocalApproval? approval;
  String? _activeMode;

  bool canApprove(LocalApproval request) =>
      approval == request &&
      request.id.isNotEmpty &&
      request.preview.trim().isNotEmpty &&
      !stopping &&
      !suspended(taskId) &&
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
  bool get bound => persisted || pending != null;

  void recover(LocalSubmission value) {
    if (persisted && workspace != value.workspace) {
      throw const LocalAgentFailure('workspace_mismatch');
    }
    pending = value;
    draft = value.content;
    workspace = value.workspace;
    if (!persisted) workspaceIdentity = value.workspaceIdentity;
    access = value.access;
  }

  void begin(LocalSubmission submission) {
    operationId = submission.operationId;
    _activeMode = submission.access == LocalAccess.execute
        ? submission.commandMode
        : null;
    _latest = null;
    children.removeWhere((_, child) => !child.active);
    taskId = null;
    activity = null;
    failure = null;
    approval = null;
    pending = null;
    draft = '';
    messages.add(
      LocalMessage(true, submission.content, submission.operationId),
    );
  }

  void finish(LocalAgentFailure? error) {
    // A completed or interrupted turn never arms a later follow-up for
    // writes. An unacknowledged operation restores its own frozen scope.
    access = LocalAccess.read;
    stopping = false;
    failure = error;
    activity = null;
    children.removeWhere((_, child) => !child.active);
    approval = null;
    taskId = null;
    operationId = null;
    _activeMode = null;
    messages.addAll(_deferred);
    _deferred.clear();
  }

  bool _child(LocalPayload data, String parent, bool ownTurn) {
    final next = LocalChildReport(data, parent: parent);
    final previous = children[next.id];
    if (next.taskId != parent ||
        (previous == null && !ownTurn) ||
        (previous != null &&
            (previous.taskId != parent ||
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

  bool apply(LocalPayload event) {
    if (event['event'] == 'report') {
      final id = event['operationId'] as String;
      final text = event['text'] as String;
      if (id.isEmpty ||
          text.trim().isEmpty ||
          (event['status'] != null && event['status'] != 'completed') ||
          _reports.contains(id) ||
          messages.any((message) => message.operationId == id)) {
        return false;
      }
      _reports.add(id);
      final report = LocalMessage(
        false,
        text,
        id,
        completed: true,
        report: true,
      );
      // A delayed report cannot split the active answer or consume a draft.
      (running ? _deferred : messages).add(report);
      return true;
    }
    if (event['event'] == 'child') {
      final parent = event['taskId'] as String;
      final ownTurn =
          running &&
          event['operationId'] == operationId &&
          (taskId == null || parent == taskId);
      if (ownTurn) taskId ??= parent;
      return _child(event['child'] as LocalPayload, parent, ownTurn);
    }
    if (!running ||
        event['operationId'] != operationId ||
        (taskId != null && event['taskId'] != taskId)) {
      return false;
    }
    taskId = event['taskId'] as String;
    switch (event['event']) {
      case 'activity':
        activity = event['action'] as String;
      case 'delta':
      case 'reset':
        if (messages.last.user) {
          messages.add(LocalMessage(false, '', operationId!));
        }
        if (event['event'] == 'reset') messages.last.content.clear();
        messages.last.content.write(event['text'] as String);
        activity = null;
      case 'approval':
        if (stopping) return false;
        final next = LocalApproval(event);
        if (next.preview.isEmpty || next.id.isEmpty) {
          throw const LocalAgentFailure('incompatible');
        }
        approval = next;
      case 'done':
        for (final item
            in (event['children'] as List? ?? const []).cast<LocalPayload>()) {
          _child(item, taskId!, true);
        }
        _latest = LocalTurnReport(event);
        if (messages.last.user && _latest!.summary != null) {
          messages.add(LocalMessage(false, '', operationId!));
        }
        if (!messages.last.user) {
          messages.last.completed = event['status'] == 'completed';
        }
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
