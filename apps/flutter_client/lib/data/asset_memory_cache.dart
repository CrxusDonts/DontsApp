import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'api_client.dart';
import 'asset_service.dart';

/// Bounded in-memory LRU cache for private workspace, proposal, and cover
/// assets, scoped to each [ApiClient] instance and cleared on session
/// sign-out, invalidation, or account switch.
class AssetMemoryCache {
  AssetMemoryCache({
    this.maxEntries = 24,
    this.maxTotalBytes = 24 * 1024 * 1024,
  });

  static final _perClient = Expando<AssetMemoryCache>('assetMemoryCache');
  static final _originRequests = Expando<Future<Uri>>('assetWebOrigin');
  static final _resolvedOrigins = Expando<Uri>('assetWebOriginResolved');

  static AssetMemoryCache forApi(ApiClient api) {
    final existing = _perClient[api];
    if (existing != null) return existing;
    final created = AssetMemoryCache();
    _perClient[api] = created;
    return created;
  }

  /// Clears all cached asset bytes and resolved web origin for [api], and
  /// advances the cache epoch so stale in-flight reads cannot repopulate it.
  static void clearForApi(ApiClient api) {
    _perClient[api]?.clear();
    _originRequests[api] = null;
    _resolvedOrigins[api] = null;
  }

  /// Synchronously returns the cached web origin for [api], if already loaded.
  static Uri? peekWebOrigin(ApiClient api) => _resolvedOrigins[api];

  /// Loads and caches the web origin for [api]. Failed lookups are not cached
  /// so explicit retries can recover cleanly.
  static Future<Uri> readWebOrigin(ApiClient api) {
    if (_resolvedOrigins[api] case final cached?) {
      return Future<Uri>.value(cached);
    }
    final inFlight = _originRequests[api];
    if (inFlight != null) return inFlight;
    late final Future<Uri> request;
    request = api.readWebOrigin().then(
      (uri) {
        if (identical(_originRequests[api], request)) {
          _resolvedOrigins[api] = uri;
          _originRequests[api] = null;
        }
        return uri;
      },
      onError: (Object error, StackTrace stackTrace) {
        if (identical(_originRequests[api], request)) {
          _originRequests[api] = null;
        }
        Error.throwWithStackTrace(error, stackTrace);
      },
    );
    _originRequests[api] = request;
    return request;
  }

  final int maxEntries;
  final int maxTotalBytes;
  final Map<String, Uint8List> _entries = <String, Uint8List>{};
  int _totalBytes = 0;
  int _epoch = 0;

  /// Monotonically incremented whenever [clear] runs, letting callers reject
  /// stale in-flight downloads from a previous session.
  int get epoch => _epoch;

  static String _key(String assetId, String? sha256) =>
      '$assetId|${sha256?.toLowerCase() ?? ''}';

  Uint8List? get(String assetId, {String? sha256}) {
    final key = _key(assetId, sha256);
    final value = _entries.remove(key);
    if (value == null) return null;
    _entries[key] = value;
    return value;
  }

  void put(
    String assetId,
    Uint8List bytes, {
    String? sha256,
    int? expectedEpoch,
  }) {
    if (expectedEpoch != null && expectedEpoch != _epoch) return;
    if (bytes.length > maxTotalBytes) return;
    final key = _key(assetId, sha256);
    final previous = _entries.remove(key);
    if (previous != null) _totalBytes -= previous.length;
    _entries[key] = bytes;
    _totalBytes += bytes.length;
    while (_entries.length > maxEntries || _totalBytes > maxTotalBytes) {
      final oldestKey = _entries.keys.first;
      final removed = _entries.remove(oldestKey);
      if (removed != null) _totalBytes -= removed.length;
    }
  }

  void removeAsset(String assetId) {
    final prefix = '$assetId|';
    final keys = _entries.keys.where((k) => k.startsWith(prefix)).toList();
    for (final key in keys) {
      final removed = _entries.remove(key);
      if (removed != null) _totalBytes -= removed.length;
    }
  }

  void clear() {
    _epoch++;
    _entries.clear();
    _totalBytes = 0;
  }
}

/// Reads [assetId] through the [ApiClient]-scoped [AssetMemoryCache],
/// guarding against stale cross-session cache writes via [AssetMemoryCache.epoch].
Future<Uint8List> readCachedAssetBytes(
  AssetService assets,
  String assetId, {
  String? sha256,
  int? maxBytes,
  CancelToken? cancelToken,
  bool bypassCache = false,
  Future<void> Function(Uint8List bytes)? verify,
}) async {
  final cache = AssetMemoryCache.forApi(assets.api);
  if (bypassCache) {
    cache.removeAsset(assetId);
  } else if (cache.get(assetId, sha256: sha256) case final cached?) {
    return cached;
  }
  final epoch = cache.epoch;
  final bytes = maxBytes == null
      ? await assets.read(assetId)
      : await assets.readWithLimit(assetId, maxBytes, cancelToken: cancelToken);
  if (verify != null) {
    await verify(bytes);
  }
  cache.put(assetId, bytes, sha256: sha256, expectedEpoch: epoch);
  return bytes;
}
