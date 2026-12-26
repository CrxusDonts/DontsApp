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
  }) : content = StringBuffer(text);

  final bool user;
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
    for (final message in (data['messages'] as List).cast<LocalPayload>()) {
      messages.add(
        LocalMessage(
          message['role'] == 'user',
          message['text'] as String,
          message['operationId'] as String,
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
        for (final item
            in (data['children'] as List? ?? const []).cast<LocalPayload>()) {
          final child = LocalChildReport(item);
          children[child.id] = child;
        }
        operationId = messages.lastWhere((message) => message.user).operationId;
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
  String? commandMode;
  bool? get commandAvailable => switch (commandMode) {
    null => null,
    'shell' || 'pipeline' => true,
    _ => false,
  };
  bool get commandBlocked =>
      access == LocalAccess.execute &&
      (commandAvailable != true ||
          (pending != null && pending!.commandMode != commandMode));
  String? operationId;
  String? taskId;
  String? activity;
  final children = <String, LocalChildReport>{};
  LocalApproval? approval;
  String? _activeMode;

  bool canApprove(LocalApproval request) =>
      approval == request &&
      request.id.isNotEmpty &&
      request.preview.trim().isNotEmpty &&
      !stopping &&
      request.shellAccess != LocalShellAccess.invalid &&
      (request.tool != 'execute' ||
          (workspace != null &&
              workspaceIssue == null &&
              (_activeMode == 'shell' || _activeMode == 'pipeline') &&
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
    children.clear();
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
    children.clear();
    approval = null;
    taskId = null;
    operationId = null;
    _activeMode = null;
  }

  bool apply(LocalPayload event) {
    if (!running ||
        event['operationId'] != operationId ||
        (taskId != null && event['taskId'] != taskId)) {
      return false;
    }
    taskId = event['taskId'] as String;
    switch (event['event']) {
      case 'child':
        final child = LocalChildReport(event['child'] as LocalPayload);
        if (children[child.id]?.running == false && child.running) return false;
        children[child.id] = child;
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
