import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../agent_submission_store.dart';
import 'local_agent_process.dart';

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
class LocalAgentStorage {
  LocalAgentStorage(
    String origin,
    String owner, {
    this.outbox = const LocalAgentSubmissionStore(),
  }) : scope = sha256
           .convert(utf8.encode(jsonEncode([origin, owner])))
           .toString();

  final String scope;
  final AgentSubmissionStore outbox;
  static const _storage = FlutterSecureStorage(
    mOptions: MacOsOptions(
      accountName: 'com.ddonts.dontsapp.flutter.local-agent',
      usesDataProtectionKeychain: false,
    ),
  );
  String get _key => 'model.v1:$scope';

  Future<T> _keychain<T>(Future<T> Function(LocalPayload data) action) async {
    try {
      final raw = await _storage.read(key: _key);
      final data = raw == null
          ? <String, dynamic>{}
          : jsonDecode(raw) as LocalPayload;
      return await action(data);
    } on LocalAgentFailure {
      rethrow;
    } catch (_) {
      throw const LocalAgentFailure('keychain');
    }
  }

  LocalModels _metadata(LocalPayload data) {
    final names = <LocalProvider, String>{};
    for (final provider in LocalProvider.values) {
      if (data[provider.name] case {'model': final String name}) {
        names[provider] = name;
      }
    }
    final active = LocalProvider.values.asNameMap()[data['provider']];
    return LocalModels(active ?? LocalProvider.openai, names);
  }

  Future<LocalModels> models() => _keychain((data) async => _metadata(data));

  Future<String> apiKey(LocalProvider provider) => _keychain((data) async {
    if (data[provider.name] case {'apiKey': final String secret}
        when secret.isNotEmpty) {
      return secret;
    }
    throw const LocalAgentFailure('missing_key');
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
    data['provider'] = provider.name;
    data[provider.name] = {'model': model.trim(), 'apiKey': secret};
    await _storage.write(key: _key, value: jsonEncode(data));
    return _metadata(data);
  });

  Future<LocalModels> forget(LocalProvider provider) => _keychain((data) async {
    data.remove(provider.name);
    if (data['provider'] == provider.name) {
      data['provider'] = _metadata(data).names.keys.firstOrNull?.name;
    }
    if (data['provider'] == null) {
      await _storage.delete(key: _key);
    } else {
      await _storage.write(key: _key, value: jsonEncode(data));
    }
    return _metadata(data);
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
    provider: LocalProvider.values.byName(data['provider'] as String),
    model: data['model'] as String,
    access: LocalAccess.values.byName(data['access'] as String),
  );

  final String conversationId;
  final String operationId;
  final String content;
  final String? workspace;
  final String? workspaceIdentity;
  final LocalProvider provider;
  final String model;
  final LocalAccess access;

  LocalSubmission authorize(String identity) => LocalSubmission(
    conversationId: conversationId,
    operationId: operationId,
    content: content,
    workspace: workspace,
    workspaceIdentity: identity,
    provider: provider,
    model: model,
    access: access,
  );

  LocalPayload toJson() => {
    'conversationId': conversationId,
    'operationId': operationId,
    'content': content,
    'workspace': workspace,
    if (workspaceIdentity != null) 'workspaceIdentity': workspaceIdentity,
    'provider': provider.name,
    'model': model,
    'access': access.name,
  };

  LocalPayload request(String apiKey) => {
    ...toJson()..remove('content'),
    'text': content,
    'apiKey': apiKey,
  };
}
