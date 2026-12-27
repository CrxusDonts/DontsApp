import 'package:flutter/foundation.dart';

import '../../data/api_client.dart';
import 'agent_protocol.dart';

const agentModelProvidersPath = '/api/v1/agent/model-providers';

String agentModelProviderPath(String id) =>
    '$agentModelProvidersPath/${Uri.encodeComponent(id)}';

const agentModelProfilesPath = '/api/v1/agent/model-profiles';

String agentModelProfilePath(String id) =>
    '$agentModelProfilesPath/${Uri.encodeComponent(id)}';

class AgentModelCatalog {
  const AgentModelCatalog({
    required this.items,
    required this.providers,
    required this.revision,
    required this.defaultProfileId,
  });

  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> providers;

  Map<String, dynamic> forPicker() {
    final byId = {for (final p in providers) p['id']: p};
    return {
      'revision': revision,
      'defaultProfileId': defaultProfileId,
      'items': [
        for (final p in items)
          {
            ...p,
            'providerName': byId[p['providerId']]?['name'],
            'providerBaseUrl': byId[p['providerId']]?['baseUrl'],
            'providerApiStyle': byId[p['providerId']]?['apiStyle'],
          },
      ],
    };
  }

  final int revision;
  final String? defaultProfileId;

  Map<String, Object?> selection(Map<String, dynamic> profile) => {
    'source': 'personal',
    'profileId': profile['id'],
    'expectedModelVersion': profile['configurationVersionId'],
    'expectedRevision': profile['revision'],
    'catalogRevision': revision,
  };
}

/// One account-scoped snapshot for the new-conversation picker on either host.
/// Existing cloud conversations still resolve their own server-side selection.
class AgentModelCatalogSource extends ChangeNotifier {
  AgentModelCatalogSource(this.api);
  final ApiClient api;
  Map<String, dynamic>? _catalog;
  Map<String, dynamic>? get catalog => _catalog;
  Future<void>? _loading;
  bool get loading => _loading != null;
  bool _disposed = false;
  bool failed = false;

  Future<void> load({bool refresh = false}) {
    if (_loading case final running?) return running;
    if (_disposed || (!refresh && _catalog != null && !failed)) {
      return Future.value();
    }
    return _loading = _load();
  }

  Future<void> _load() async {
    try {
      final value = await readAgentModelCatalog(api);
      if (_disposed) return;
      remember(value.forPicker());
    } catch (_) {
      if (!_disposed) failed = true;
    } finally {
      _loading = null;
      if (!_disposed) notifyListeners();
    }
  }

  void remember(Map<String, dynamic> value) {
    // A cloud conversation can deliver its snapshot after Settings closed.
    if (_disposed || identical(_catalog, value)) return;
    final incoming = value['revision'];
    final latest = _catalog?['revision'];
    if (latest is int && (incoming is! int || incoming < latest)) return;
    _catalog = value;
    failed = false;
  }

  @override
  void dispose() {
    _disposed = true;
    _catalog = null;
    super.dispose();
  }
}

/// Only currently usable profiles appear in the account picker or serve a new turn.
Iterable<Map<String, dynamic>> availableAgentProfiles(
  Map<String, dynamic>? catalog,
) =>
    agentList(catalog?['items'])
        .where((p) => p['enabled'] == true && p['archived'] != true);

Future<AgentModelCatalog> readAgentModelCatalog(ApiClient api) async {
  try {
    return await _readCatalogSnapshot(api);
  } on ApiException catch (e) {
    if (e.code != 'revision_conflict') rethrow;
    return _readCatalogSnapshot(api);
  }
}

Future<AgentModelCatalog> _readCatalogSnapshot(ApiClient api) async {
  const conflict = ApiException(
    code: 'revision_conflict',
    message: '模型目录已变化，请重新读取。',
  );
  final providerCatalog = agentMap(await api.get(agentModelProvidersPath));
  final first = agentMap(
    await api.get(agentModelProfilesPath, query: {'limit': 20}),
  );
  final revision = first['revision'];
  if (revision is! int) throw const FormatException('模型目录响应无效。');
  if (providerCatalog['revision'] != revision) throw conflict;
  final items = agentList(first['items']);
  final seen = <String>{};
  var cursor = first['nextCursor'];
  while (cursor is String && cursor.isNotEmpty) {
    if (!seen.add(cursor)) throw const FormatException('模型目录游标无效。');
    final page = agentMap(
      await api.get(
        agentModelProfilesPath,
        query: {'limit': 20, 'cursor': cursor},
      ),
    );
    if (page['revision'] != revision ||
        page['defaultSource'] != first['defaultSource'] ||
        page['defaultProfileId'] != first['defaultProfileId']) {
      throw conflict;
    }
    items.addAll(agentList(page['items']));
    cursor = page['nextCursor'];
  }
  return AgentModelCatalog(
    items: items,
    providers: agentList(providerCatalog['items']),
    revision: revision,
    defaultProfileId: first['defaultSource'] == 'personal'
        ? first['defaultProfileId'] as String?
        : null,
  );
}

Map<String, Object?> agentModelProfileBody(Map<String, dynamic>? profile) {
  final options = agentMap(profile?['options']);
  return {
    'baseRevision': profile?['revision'] ?? 0,
    'name': profile?['name'] ?? '',
    'providerId': profile?['providerId'],
    'modelName': profile?['modelName'] ?? '',
    'enabled': profile?['enabled'] ?? true,
    'reasoningSummary': profile?['reasoningSummary'] ?? false,
    'reasoningEffort': options['reasoningEffort'],
    'maxOutputTokens': options['outputCapSource'] == 'model_default'
        ? null
        : options['maxOutputTokens'],
    'contextWindowTokens': options['contextWindowTokens'] is int
        ? options['contextWindowTokens'] as int
        : null,
    'requestTimeoutSeconds': options['requestTimeoutSeconds'] ?? 180,
    'supportedEfforts': profile?['supportedEfforts'] ?? const <String>[],
    'supportsVision': profile?['supportsVision'],
  };
}

bool agentModelMutationRejected(ApiException error) =>
    error.code != 'operation_conflict' &&
    error.code != 'invalid_response' &&
    (error.statusCode ?? 0) >= 400 &&
    (error.statusCode ?? 0) < 500;
