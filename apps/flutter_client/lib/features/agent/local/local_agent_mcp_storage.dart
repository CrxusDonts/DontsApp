part of 'local_agent_storage.dart';

/// The settings UI only receives the connection's public fields, never a saved
/// Bearer. A local submission stores just [LocalMcpConnection.revision].
abstract interface class LocalMcpSettings {
  Future<LocalMcpConnection?> mcp();
  Future<LocalMcpConnection> saveMcp({
    required String? expectedRevision,
    required String endpoint,
    required List<String> readTools,
    required bool authenticated,
    bool publicDns = false,
    String token = '',
  });
  Future<void> forgetMcp(String expectedRevision);
}

class LocalMcpConnection {
  LocalMcpConnection._(
    this.revision,
    this.endpoint,
    this.readTools,
    this.authenticated,
    this.publicDns,
  );

  final String revision;
  final String endpoint;
  final List<String> readTools;
  final bool authenticated;
  final bool publicDns;

  static bool supportsPublicDns(String address) {
    final uri = Uri.tryParse(address.trim());
    return uri != null &&
        uri.scheme == 'https' &&
        _publicHost(uri.host, allowIp: false);
  }

  String get host => Uri.parse(endpoint).host;
  bool _includes(String value) =>
      endpoint.contains(value) || readTools.any((name) => name.contains(value));
}

String _mcpRevision(String revision) {
  if (!RegExp(
    r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
  ).hasMatch(revision)) {
    throw const LocalAgentFailure('mcp_changed');
  }
  return revision;
}

// No DNS or network operations while editing. The helper independently checks
// the target and pins the resolved public addresses after approval.
String _mcpEndpoint(String input, {required bool publicDns}) {
  final url = input.trim();
  final uri = Uri.tryParse(url);
  if (url.length > 2048 ||
      uri == null ||
      !RegExp(
        r'^https://(?:[A-Za-z0-9.-]+|\[[a-fA-F0-9:]+\])(?::[0-9]{1,5})?/[A-Za-z0-9_./~-]*$',
      ).hasMatch(url) ||
      uri.port <= 0 ||
      uri.port > 65535 ||
      url.contains('//', 8) ||
      url.split('/').any((part) => part == '.' || part == '..') ||
      !_publicHost(uri.host, allowIp: !publicDns)) {
    throw const LocalAgentFailure('mcp_endpoint');
  }
  return url;
}

bool _publicHost(String host, {required bool allowIp}) {
  final literal = InternetAddress.tryParse(host);
  if (literal == null) {
    final parts = host.split('.');
    return parts.length > 1 &&
        !const {
          'local',
          'internal',
          'localhost',
          'arpa',
          'invalid',
        }.contains(parts.last) &&
        !RegExp(r'^\d').hasMatch(parts.last) &&
        parts.every(
          (part) =>
              part.isNotEmpty &&
              part.length <= 63 &&
              !part.startsWith('-') &&
              !part.endsWith('-'),
        );
  }
  if (!allowIp ||
      literal.isLoopback ||
      literal.isLinkLocal ||
      literal.isMulticast) {
    return false;
  }
  final bytes = literal.rawAddress;
  final a = bytes[0], b = bytes[1], c = bytes[2];
  if (literal.type == InternetAddressType.IPv6) {
    return a & 0xe0 == 0x20 &&
        !(a == 0x20 && b == 2) &&
        !(a == 0x20 && b == 1 && (c < 2 || c == 0x0d && bytes[3] == 0xb8)) &&
        !(a == 0x3f && (b == 0xfe || b == 0xff && c < 16));
  }
  if (host != literal.address || a >= 224) return false;
  return switch (a) {
    0 || 10 || 127 => false,
    100 => b < 64 || b > 127,
    172 => b < 16 || b > 31,
    192 => !(b == 168 || b == 0 && (c == 0 || c == 2) || b == 88 && c == 99),
    198 => !(b == 18 || b == 19 || b == 51 && c == 100),
    203 => b != 0 || c != 113,
    _ => true,
  };
}

List<String> _mcpTools(List<String> input) {
  if (input.isEmpty || input.length > 16) {
    throw const LocalAgentFailure('mcp_tools');
  }
  // Catch common paste mistakes here. The helper enforces the full policy,
  // including provider-specific rules and the server's read-only annotation.
  final mutation = RegExp(
    r'(^|[_.-])(add|apply|create|delete|edit|exec|execute|modify|patch|publish|push|'
    r'remove|replace|save|send|set|shell|submit|update|upload|upsert|write)([_.-]|$)',
  );
  final seen = <String>{};
  final names = input.map((item) => item.trim()).toList();
  for (final name in names) {
    final normalized = name
        .replaceAllMapped(
          RegExp(r'([a-z0-9])([A-Z])'),
          (match) => '${match[1]}_${match[2]}',
        )
        .toLowerCase();
    if (mutation.hasMatch(normalized) ||
        !RegExp(r'^[a-zA-Z][a-zA-Z0-9_.-]{0,127}$').hasMatch(name) ||
        !seen.add(name.toLowerCase())) {
      throw const LocalAgentFailure('mcp_tools');
    }
  }
  return List.unmodifiable(names);
}

class _LocalMcpVault {
  _LocalMcpVault(this.scope);
  final String scope;
  static const _secure = FlutterSecureStorage(
    mOptions: MacOsOptions(
      accountName: 'com.ddonts.dontsapp.flutter.local-agent.mcp',
      usesDataProtectionKeychain: false,
    ),
  );
  String get _metadata => 'mcp.connection.v1:$scope';
  String get _bearer => 'mcp.bearer.v1:$scope';

  Future<_McpRecord?> read() async {
    final raw = await _secure.read(key: _metadata);
    if (raw == null) return null;
    final data = jsonDecode(raw) as LocalPayload;
    final publicDns = data['publicDns'] as bool? ?? false;
    final connection = LocalMcpConnection._(
      _mcpRevision(data['revision'] as String),
      _mcpEndpoint(data['endpoint'] as String, publicDns: publicDns),
      _mcpTools((data['readTools'] as List).cast<String>()),
      data['authenticated'] as bool,
      publicDns,
    );
    final salt = data['salt'] as String?;
    final proof = data['proof'] as String?;
    if (connection.authenticated != (salt != null) ||
        connection.authenticated != (proof != null)) {
      throw const LocalAgentFailure('keychain');
    }
    return _McpRecord(connection, salt, proof);
  }

  Future<LocalMcpConnection> save({
    required String? expectedRevision,
    required String endpoint,
    required List<String> readTools,
    required bool authenticated,
    required bool publicDns,
    required String token,
    required LocalPayload models,
  }) async {
    final old = await read();
    if (old?.connection.revision != expectedRevision) {
      throw const LocalAgentFailure('mcp_changed');
    }
    final next = LocalMcpConnection._(
      const Uuid().v4(),
      _mcpEndpoint(endpoint, publicDns: publicDns),
      _mcpTools(readTools),
      authenticated,
      publicDns,
    );
    String? salt;
    String? proof;
    if (authenticated) {
      if (token.isNotEmpty) {
        if (token.length > 8192 ||
            !RegExp(r'^[A-Za-z0-9._~+/-]+={0,2}$').hasMatch(token) ||
            next._includes(token)) {
          throw const LocalAgentFailure('mcp_token');
        }
        salt = const Uuid().v4();
        proof = _McpRecord.binding(salt, token);
      } else {
        // Never carry an existing Bearer to another destination.
        if (old == null ||
            !old.connection.authenticated ||
            old.connection.endpoint != next.endpoint) {
          throw const LocalAgentFailure('mcp_token_required');
        }
        salt = old.salt;
        proof = old.proof;
      }
    }
    final record = _McpRecord(next, salt, proof);
    record.checkAll(models);
    final raw = jsonEncode({
      'revision': next.revision,
      'endpoint': next.endpoint,
      'readTools': next.readTools,
      'authenticated': authenticated,
      'publicDns': publicDns,
      if (authenticated) ...{'salt': salt, 'proof': proof},
    });
    // A partial write cannot route the new token to the old service. A
    // request must match both the saved revision and this private binding.
    if (authenticated && token.isNotEmpty) {
      await _secure.write(key: _bearer, value: token);
    } else if (!authenticated) {
      await _secure.delete(key: _bearer);
    }
    await _secure.write(key: _metadata, value: raw);
    return next;
  }

  Future<void> forget(String expectedRevision) async {
    if ((await read())?.connection.revision != expectedRevision) {
      throw const LocalAgentFailure('mcp_changed');
    }
    await _secure.delete(key: _bearer);
    await _secure.delete(key: _metadata);
  }

  Future<LocalPayload> forRequest(String revision, LocalPayload models) async {
    final saved = await read();
    if (saved == null || saved.connection.revision != revision) {
      throw const LocalAgentFailure('mcp_changed');
    }
    saved.checkAll(models);
    final connection = saved.connection;
    String? credential;
    if (connection.authenticated) {
      credential = await _secure.read(key: _bearer);
      if (credential == null ||
          !saved.matches(credential) ||
          connection._includes(credential)) {
        throw const LocalAgentFailure('mcp_changed');
      }
    }
    return {
      'endpoint': connection.endpoint,
      'readTools': connection.readTools,
      if (connection.publicDns) 'publicDns': true,
      'token': ?credential,
    };
  }
}

/// Keychain-only check for accidental credential reuse and interrupted writes.
/// It is never exposed as a version, used for authentication or sent in IPC.
class _McpRecord {
  _McpRecord(this.connection, this.salt, this.proof);
  final LocalMcpConnection connection;
  final String? salt;
  final String? proof;

  static String binding(String salt, String value) =>
      sha256.convert(utf8.encode(jsonEncode([salt, value]))).toString();

  bool matches(String value) => salt != null && binding(salt!, value) == proof;

  void checkModel(String apiKey, String model) {
    if (matches(apiKey) || matches(model) || connection._includes(apiKey)) {
      throw const LocalAgentFailure('mcp_credential_conflict');
    }
  }

  void checkAll(LocalPayload models) {
    for (final provider in LocalProvider.values) {
      if (models[provider.name] case {
        'apiKey': final String key,
        'model': final String model,
      }) {
        checkModel(key, model);
      }
    }
  }
}
