import 'dart:async';
import 'dart:convert';
import 'dart:io' show InternetAddress, InternetAddressType;

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../agent_submission_store.dart';
import 'local_agent_process.dart';

part 'local_agent_mcp_storage.dart';

enum LocalProvider {
  openai('GPT Responses', 'gpt-6.2-sol'),
  gemini('Gemini', 'gemini-4-hydrogen');

  const LocalProvider(this.label, this.suggestedModel);
  final String suggestedModel;
  final String label;
}

enum LocalAccess {
  read('只读'),
  edit('可编辑'),
  execute('可执行');

  const LocalAccess(this.label);
  final String label;
}

class LocalModels {
  const LocalModels([
    this.selected = LocalProvider.openai,
    this.names = const {},
  ]);
  final LocalProvider selected;
  final Map<LocalProvider, String> names;
  String? get model => names[selected];
}

/// The secure record belongs to the signed-in account and this API origin.
/// Only non-secret model names are retained by the UI between requests.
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
  static const _storage = FlutterSecureStorage(
    mOptions: MacOsOptions(
      accountName: 'com.ddonts.dontsapp.flutter.local-agent',
      usesDataProtectionKeychain: false,
    ),
  );
  String get _key => 'model.v1:$scope';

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

  Future<T> _keychain<T>(Future<T> Function(LocalPayload data) action) =>
      _locked(() async {
        final raw = await _storage.read(key: _key);
        final data = raw == null
            ? <String, dynamic>{}
            : jsonDecode(raw) as LocalPayload;
        return action(data);
      });

  LocalModels _metadata(LocalPayload data) {
    if (data.isEmpty) return const LocalModels();
    final selected = LocalProvider.values.byName(data['provider'] as String);
    final names = {
      for (final provider in LocalProvider.values)
        if (data.containsKey(provider.name))
          provider: data[provider.name]['model'] as String,
    };
    if (!names.containsKey(selected)) throw const LocalAgentFailure('keychain');
    return LocalModels(selected, names);
  }

  Future<LocalModels> models() => _keychain((data) async => _metadata(data));

  String _apiKey(LocalPayload data, LocalProvider provider) {
    if (data[provider.name] case {'apiKey': final String secret}
        when secret.isNotEmpty) {
      return secret;
    }
    throw const LocalAgentFailure('missing_key');
  }

  /// Fetch the model and credential under the same account lock. A change
  /// from another window must not redirect a pending turn to a new model.
  Future<({LocalModels models, LocalPayload? authorization})> resumeCredentials(
    LocalProvider provider,
    String model, {
    String? mcpRevision,
  }) => _keychain((data) async {
    final models = _metadata(data);
    if (models.selected != provider || models.model != model) {
      return (models: models, authorization: null);
    }
    final key = _apiKey(data, provider);
    final mcp = mcpRevision == null
        ? null
        : await _mcp.forRequest(mcpRevision, data);
    return (
      models: models,
      authorization: <String, dynamic>{
        'provider': provider.name,
        'model': model,
        'apiKey': key,
        'mcp': ?mcp,
      },
    );
  });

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
  }) => _keychain(
    (models) => _mcp.save(
      expectedRevision: expectedRevision,
      endpoint: endpoint,
      readTools: readTools,
      authenticated: authenticated,
      publicDns: publicDns,
      token: token,
      models: models,
    ),
  );

  @override
  Future<void> forgetMcp(String expectedRevision) =>
      _locked(() => _mcp.forget(expectedRevision));

  /// Resolve credentials for this exact operation. Nothing from this payload
  /// goes into the outbox, a log or a long-lived controller field.
  Future<LocalPayload> request(LocalSubmission submission) =>
      _keychain((models) async {
        if (!submission.validWorkspace) {
          throw const LocalAgentFailure('unverified_submission');
        }
        if (!submission.validMode) {
          throw const LocalAgentFailure('command_unavailable');
        }
        final key = _apiKey(models, submission.provider);
        final revision = submission.mcpRevision;
        return {
          ...submission._input,
          'text': submission.content,
          'apiKey': key,
          if (revision != null) 'mcp': await _mcp.forRequest(revision, models),
        };
      });

  Future<LocalModels> configure(
    LocalProvider provider, {
    required String model,
    required String apiKey,
  }) => _keychain((data) async {
    final secret = apiKey.trim().isNotEmpty
        ? apiKey.trim()
        : data[provider.name]?['apiKey'];
    if (secret is! String || secret.isEmpty) {
      throw const LocalAgentFailure('missing_key');
    }
    if (secret.length > 8192 ||
        secret.codeUnits.any((c) => c <= 32 || c >= 127)) {
      throw const LocalAgentFailure('key_format');
    }
    if (secret == model.trim() ||
        !RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._:-]{0,159}$')
            .hasMatch(model.trim())) {
      throw const LocalAgentFailure('model_name');
    }
    final connection = await _mcp.read();
    connection?.checkModel(secret, model.trim());
    data['provider'] = provider.name;
    data[provider.name] = {'model': model.trim(), 'apiKey': secret};
    final updated = _metadata(data);
    await _storage.write(key: _key, value: jsonEncode(data));
    return updated;
  });

  Future<LocalModels> forget(LocalProvider provider) => _keychain((data) async {
    data.remove(provider.name);
    if (data['provider'] == provider.name) {
      final next = LocalProvider.values
          .where((p) => data.containsKey(p.name))
          .firstOrNull;
      if (next == null) {
        await _storage.delete(key: _key);
        return const LocalModels();
      }
      data['provider'] = next.name;
    }
    final updated = _metadata(data);
    await _storage.write(key: _key, value: jsonEncode(data));
    return updated;
  });

  // A namespace disjoint from any cloud origin or conversation. Only an
  // unacknowledged submission lives here. API keys are fetched separately.
  static const _local = 'local-agent-v1';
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
    required this.provider,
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
    provider: LocalProvider.values.byName(data['provider'] as String),
    model: data['model'] as String,
    access: LocalAccess.values.byName(data['access'] as String),
  );

  final String conversationId;
  final String operationId;
  final String content;
  final String? workspace;
  final String? workspaceIdentity;
  final String? mcpRevision;
  final String? commandMode;
  final LocalProvider provider;
  final String model;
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
    'provider': provider.name,
    'model': model,
    'access': access.name,
    'commandMode': ?commandMode,
  };

  LocalPayload toJson() => {
    ..._input,
    'content': content,
    if (mcpRevision case final revision?) 'mcpRevision': _mcpRevision(revision),
  };
}
