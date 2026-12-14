import 'dart:collection';
import 'dart:convert';

import 'package:flutter/services.dart';

/// Bridges image formats that Flutter's bundled Skia codec may reject (such as
/// AVIF or HEIC returned for captured external cover assets) through the host
/// platform's native image decoder (`ImageIO` on macOS, `ImageDecoder` on
/// Android) and returns PNG bytes that `Image.memory` can render cleanly.
class PlatformImageDecoder {
  PlatformImageDecoder._();

  static const MethodChannel _channel = MethodChannel('dontsapp/image_decode');
  static const int _maxCachedEntries = 24;
  static const int _maxCachedBytes = 12 * 1024 * 1024;

  static final LinkedHashMap<String, Uint8List> _pngCache =
      LinkedHashMap<String, Uint8List>();
  static final Map<String, Future<Uint8List?>> _pending =
      <String, Future<Uint8List?>>{};
  static int _cachedBytes = 0;

  /// Synchronously returns already-decoded PNG bytes for [bytes] if cached.
  static Uint8List? peekPng(Uint8List bytes) {
    if (bytes.isEmpty) return null;
    final key = _cacheKey(bytes);
    final cached = _pngCache.remove(key);
    if (cached != null) {
      _pngCache[key] = cached;
    }
    return cached;
  }

  /// Attempts to decode [bytes] via the native platform decoder into PNG bytes.
  /// Returns `null` when no native channel is registered (e.g. unit tests) or
  /// the image cannot be decoded.
  static Future<Uint8List?> decodeToPng(Uint8List bytes) {
    if (bytes.isEmpty) return Future<Uint8List?>.value(null);
    final key = _cacheKey(bytes);
    final cached = _pngCache.remove(key);
    if (cached != null) {
      _pngCache[key] = cached;
      return Future<Uint8List?>.value(cached);
    }
    final existing = _pending[key];
    if (existing != null) return existing;

    final future = _invoke(bytes).then((decoded) {
      _pending.remove(key);
      if (decoded != null && decoded.isNotEmpty) {
        _store(key, decoded);
        return decoded;
      }
      return null;
    });
    _pending[key] = future;
    return future;
  }

  static Future<Uint8List?> _invoke(Uint8List bytes) async {
    try {
      final result = await _channel.invokeMethod<Uint8List>(
        'decodeToPng',
        bytes,
      );
      if (result == null || result.isEmpty) return null;
      return result;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static void _store(String key, Uint8List pngBytes) {
    if (pngBytes.length > _maxCachedBytes) return;
    final previous = _pngCache.remove(key);
    if (previous != null) _cachedBytes -= previous.length;
    _pngCache[key] = pngBytes;
    _cachedBytes += pngBytes.length;
    while (_pngCache.length > _maxCachedEntries ||
        _cachedBytes > _maxCachedBytes) {
      final evictedKey = _pngCache.keys.first;
      final evicted = _pngCache.remove(evictedKey);
      if (evicted != null) _cachedBytes -= evicted.length;
    }
  }

  static String _cacheKey(Uint8List bytes) {
    final len = bytes.length;
    final sampleCount = len < 32 ? len : 32;
    final head = base64Encode(bytes.sublist(0, sampleCount));
    final tail = len <= 32 ? '' : base64Encode(bytes.sublist(len - 32, len));
    return '$len:$head:$tail';
  }

  /// Clears cached decoded PNG entries (for tests or memory pressure).
  static void clearCache() {
    _pngCache.clear();
    _pending.clear();
    _cachedBytes = 0;
  }
}
