import 'dart:async';
import 'dart:convert';
import 'dart:io' show InternetAddress, InternetAddressType;

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../agent_submission_store.dart';
import 'local_agent_models.dart';
import 'local_agent_process.dart';

part 'local_agent_mcp_storage.dart';

enum LocalAccess {
  read('只读'),
  edit('可编辑'),
  execute('可执行');

  const LocalAccess(this.label);
  final String label;
}

/// A private outbox per server and account. Only explicitly enabled external
/// tools need credentials from the macOS keychain.
class LocalAgentStorage implements LocalMcpSettings {
  LocalAgentStorage(
    String origin,
    String owner, {
    this.outbox = const LocalAgentSubmissionStore(),
  }) : scope = sha256
           .convert(utf8.encode(jsonEncode([origin, owner])))
           .toString();

  final String scope;
  final AgentSubmissionStore outbox;
  late final _mcp = _LocalMcpVault(scope);
  static final _lastAccess = <String, Future<void>>{};

  // Serialize credential changes and one-turn request assembly, including
  // across controllers recreated for the same account.
  Future<T> _locked<T>(Future<T> Function() action) async {
    final previous = _lastAccess[scope];
    final done = Completer<void>();
    _lastAccess[scope] = done.future;
    try {
      if (previous != null) await previous;
      return await action();
    } on LocalAgentFailure {
      rethrow;
    } catch (_) {
      throw const LocalAgentFailure('keychain');
    } finally {
      if (_lastAccess[scope] == done.future) _lastAccess.remove(scope);
      done.complete();
    }
  }

  @override
  Future<LocalMcpConnection?> mcp() =>
      _locked(() async => (await _mcp.read())?.connection);

  @override
  Future<LocalMcpConnection> saveMcp({
    required String? expectedRevision,
    required String endpoint,
    required List<String> readTools,
    required bool authenticated,
    bool publicDns = false,
    String token = '',
  }) => _locked(
    () => _mcp.save(
      expectedRevision: expectedRevision,
      endpoint: endpoint,
      readTools: readTools,
      authenticated: authenticated,
      publicDns: publicDns,
      token: token,
    ),
  );

  @override
  Future<void> forgetMcp(String expectedRevision) =>
      _locked(() => _mcp.forget(expectedRevision));

  Future<LocalPayload> mcpForRequest(String revision) =>
      _locked(() => _mcp.forRequest(revision));

  Future<LocalPayload> request(LocalSubmission submission) async {
    if (!submission.validWorkspace) {
      throw const LocalAgentFailure('unverified_submission');
    }
    if (!submission.validMode) {
      throw const LocalAgentFailure('command_unavailable');
    }
    return {
      ...submission._input,
      'text': submission.content,
      if (submission.mcpRevision case final revision?)
        'mcp': await mcpForRequest(revision),
    };
  }

  // Never send a staged request to a destination the user didn't select.
  static const _local = 'local-agent-v2';
  Future<List<LocalPayload>> pending() => outbox.list(_local, scope, _local);
  Future<void> stage(LocalSubmission submission) =>
      outbox.write(_local, scope, _local, submission.toJson());
  Future<void> confirm(LocalSubmission submission) =>
      outbox.remove(_local, scope, _local, submission.operationId);
}

class LocalSubmission {
  const LocalSubmission({
    required this.conversationId,
    required this.operationId,
    required this.content,
    required this.workspace,
    this.workspaceIdentity,
    this.mcpRevision,
    this.commandMode,
    required this.model,
    required this.access,
  });

  factory LocalSubmission.read(LocalPayload data) => LocalSubmission(
    conversationId: data['conversationId'] as String,
    operationId: data['operationId'] as String,
    content: data['content'] as String,
    workspace: data['workspace'] as String?,
    workspaceIdentity: data['workspaceIdentity'] as String?,
    mcpRevision: data['mcpRevision'] as String?,
    commandMode: data['commandMode'] as String?,
    model: readLocalModel(data['model']),
    access: LocalAccess.values.byName(data['access'] as String),
  );

  final String conversationId;
  final String operationId;
  final String content;
  final String? workspace;
  final String? workspaceIdentity;
  final String? mcpRevision;
  final String? commandMode;
  final LocalModel model;
  final LocalAccess access;

  // A damaged grant must not discard the draft or turn into fresh authority.
  bool get validWorkspace => workspace == null
      ? workspaceIdentity == null && access == LocalAccess.read
      : workspaceIdentity?.isNotEmpty == true;

  bool get validMode =>
      commandMode == (access == LocalAccess.execute ? 'shell' : null);

  LocalPayload get _input => {
    'conversationId': conversationId,
    'operationId': operationId,
    'workspace': workspace,
    'workspaceIdentity': ?workspaceIdentity,
    'model': model.toJson(),
    'access': access.name,
    'commandMode': ?commandMode,
  };

  LocalPayload toJson() => {
    ..._input,
    'content': content,
    if (mcpRevision case final revision?) 'mcpRevision': _mcpRevision(revision),
  };
}
