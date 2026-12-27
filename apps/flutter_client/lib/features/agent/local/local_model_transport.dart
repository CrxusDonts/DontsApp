import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../data/api_client.dart';
import '../../../data/event_stream.dart';

/// A single process belongs to a single sign-in. The helper can propose
/// model input, never a destination, HTTP options or a credential.
class LocalModelTransport {
  LocalModelTransport(this._api, this._deliver)
    : _signedIn = _api.sessionGuard();

  final ApiClient _api;
  final bool Function() _signedIn;
  final void Function(String id, String data) _deliver;
  final _pending = <String, CancelToken>{};
  bool _closed = false;

  void start(String id, Map<String, dynamic> request) {
    if (_closed || _pending.containsKey(id)) return;
    if (!_signedIn()) {
      _error(id, 'model_auth');
      return;
    }
    final cancel = CancelToken();
    _pending[id] = cancel;
    unawaited(_invoke(id, request, cancel));
  }

  Future<void> _invoke(
    String id,
    Map<String, dynamic> request,
    CancelToken cancel,
  ) async {
    try {
      final response = _api.postStream(
        '/api/v1/agent/model-invocations',
        data: request,
        cancelToken: cancel,
      );
      await for (final data in eventData(response, maxLength: 512 * 1024)) {
        if (cancel.isCancelled || _closed) return;
        if (!_signedIn()) {
          _error(id, 'model_auth');
          return;
        }
        final frame = jsonDecode(data) as Map<String, dynamic>;
        final type = frame['type'];
        if (type != 'chunk' && type != 'complete' && type != 'error') {
          throw const FormatException('Invalid model event');
        }
        _deliver(id, data);
        if (type != 'chunk') return;
      }
      // A tool request is not executable when its terminal event never arrived.
      if (!cancel.isCancelled) _error(id, 'model_unavailable');
    } on ApiException catch (error) {
      if (!cancel.isCancelled) {
        _error(id, switch (error.statusCode) {
          401 || 403 => 'model_auth',
          409 => 'model_changed',
          413 => 'context_overflow',
          _ => 'model_unavailable',
        });
      }
    } catch (_) {
      if (!cancel.isCancelled) _error(id, 'model_unavailable');
    } finally {
      if (identical(_pending[id], cancel)) _pending.remove(id);
      if (!cancel.isCancelled) cancel.cancel();
    }
  }

  void _error(String id, String code) {
    if (_closed) return;
    _deliver(
      id,
      jsonEncode({
        'type': 'error',
        'failure': {'code': code},
      }),
    );
  }

  void cancel(String id) => _pending.remove(id)?.cancel();

  void dispose() {
    _closed = true;
    for (final cancel in _pending.values.toList()) {
      cancel.cancel();
    }
    _pending.clear();
  }
}
