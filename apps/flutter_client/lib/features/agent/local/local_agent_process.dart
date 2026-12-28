import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:path_provider/path_provider.dart';

import '../../../data/api_client.dart';
import '../agent_status_meta.dart';
import 'local_model_transport.dart';

typedef LocalPayload = Map<String, dynamic>;

class LocalAgentFailure implements Exception {
  const LocalAgentFailure(this.code);
  final String code;

  // A helper or model exception can contain the request. Only surface
  // locally authored text. Never include raw stdout/stderr or the exception.
  String get message => switch (code) {
    'missing_helper' => '找不到本机 Agent，请检查应用安装。',
    'incompatible' => '本机 Agent 版本不兼容，请更新应用。',
    'disconnected' => '本机连接已断开。请重新连接，核对上次执行结果。',
    'invalid_request' => '无法受理这条消息，请检查输入和模型设置。',
    'not_found' => '在本机找不到这段对话。',
    'workspace_unavailable' => '无法访问项目，请重新选择原目录授权。',
    'workspace_mismatch' => '此对话已绑定项目，请选择原目录，或新建对话。',
    'unverified_submission' => '无法核对待发消息的项目授权。请改为草稿，再选择项目权限。',
    'workspace_reauthorize' => '请点击项目名称，重新选择原目录授权后再发送。',
    'busy' => '本机任务仍在运行，请先停止任务。',
    'operation_conflict' => '发送记录冲突，请重新连接并核对对话。',
    'scope_required' => agentBlockerLabel(code),
    'model_auth' => '无法验证当前账号或模型服务，请检查登录状态和模型设置。',
    'model_unavailable' => '模型服务暂不可用，请检查网络后重试。',
    'model_changed' => '原模型配置已变更，请重新选择模型或停止原任务。',
    'catalog_unavailable' => '暂时无法读取模型服务，请检查网络后重试。',
    'model_missing' => '请先在设置的模型服务中配置可用模型。',
    'storage_error' => '无法访问本机记录。请检查权限、可用空间和应用版本，记录也可能已损坏。',
    'outbox_cleanup' => '本机已接收消息，但未能清理待发记录。重连时会再次核对，无需重发。',
    'conversation_full' => '这段对话已达到容量上限，请新建本机对话。',
    'keychain' => '无法访问钥匙串，请检查系统授权后重试。',
    'command_unavailable' => '命令权限已变化，请核对项目并重新选择权限。',
    'command_git_unavailable' =>
      '请确认已安装 Apple 命令行工具，并选择含 .git 目录的普通 Git 仓库根目录。',
    'command_runtime_unavailable' => '请确认已在标准目录安装已签名的 JDK 或 Node.js。',
    'history_too_short' => '历史消息还不够长，暂时无需压缩上下文。',
    'compact_timeout' => '还没收到压缩结果。可以先切换到其他对话，收到回执后会更新这里的上下文。',
    'too_long' => '单条消息最多 65,536 个字符，请分段发送。',
    'mcp_changed' => '外部工具连接已变更或不可用。请核对连接，待发消息需改为草稿后重新勾选。',
    'mcp_credential_conflict' => '外部工具的名称或地址中不能包含密钥。',
    'child_expired' => '这项子任务已结束或不再属于当前任务。',
    'budget_exhausted' => '本轮模型请求或工具次数已用尽，请缩小任务范围后继续。',
    'approval_expired' => '这次审批已失效，请核对任务状态。',
    'interrupted' => '上次运行已中断，请检查项目中的更改。',
    'outcome_unknown' => '执行结果尚未确认，请先核对操作记录，避免重复执行。',
    'cancelled' => '已停止本次运行。',
    'timeout' => '本机 Agent 响应超时，请核对任务状态。',
    _ => '本机 Agent 运行失败，请检查设置后重试。',
  };
}

/// One process per signed-in account. No automatic restart or replay:
/// callers must read back the persisted state after a broken connection.
class LocalAgentProcess {
  LocalAgentProcess(
    this.scope, {
    required this._api,
    this.launch,
    this.supportDirectory = getApplicationSupportDirectory,
  });

  final String scope;
  final ApiClient _api;
  LocalModelTransport? _models;
  final Future<Process> Function(String scope)? launch;
  final Future<Directory> Function() supportDirectory;
  final _events = StreamController<LocalPayload>.broadcast();
  final _pending = <String, Completer<LocalPayload>>{};
  Process? _process;
  Future<void>? _stopping;
  bool get connected => _process != null;
  bool _disposed = false;
  int _nextId = 0;

  Stream<LocalPayload> get events => _events.stream;

  Future<Process> _launch() async {
    const override = String.fromEnvironment('DONTS_AGENT_EXECUTABLE');
    final contents = File(Platform.resolvedExecutable).parent.parent;
    final executable = kDebugMode && override.startsWith('/')
        ? override
        : '${contents.path}/Helpers/donts-agent.app/Contents/MacOS/donts-agent';
    if (!await File(executable).exists()) {
      throw const LocalAgentFailure('missing_helper');
    }
    final support = await supportDirectory();
    if (_disposed) throw const LocalAgentFailure('disconnected');
    final data = Directory('${support.path}/agent-local-v1/$scope');
    return Process.start(
      executable,
      ['--mac-app', '--data-dir', data.absolute.path],
      includeParentEnvironment: false,
      environment: {
        for (final key in ['HOME', 'TMPDIR', 'LANG', 'PATH', 'USER'])
          key: ?Platform.environment[key],
      },
    );
  }

  Future<void> connect() async {
    if (_process != null) return;
    await _stopping;
    if (_disposed) throw const LocalAgentFailure('disconnected');
    final Process process;
    try {
      process = await (launch?.call(scope) ?? _launch());
    } on LocalAgentFailure {
      rethrow;
    } catch (_) {
      throw const LocalAgentFailure('disconnected');
    }
    if (_disposed) {
      process.kill();
      throw const LocalAgentFailure('disconnected');
    }
    _process = process;
    _models = LocalModelTransport(_api, (id, data) {
      if (!identical(process, _process)) return;
      try {
        _write(process, 'modelFrame', id, {'callId': id, 'data': data});
      } catch (_) {
        _disconnect(process);
      }
    });
    void end([Object? _]) => _disconnect(process);
    unawaited(process.stdin.done.catchError(end));
    unawaited(process.stderr.drain<void>().catchError(end));
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            if (!identical(process, _process)) return;
            try {
              _receive(jsonDecode(line) as LocalPayload);
            } catch (_) {
              _disconnect(process, 'incompatible');
            }
          },
          onError: end,
          onDone: end,
          cancelOnError: true,
        );
    try {
      final result = await request('hello');
      if (result['version'] != 6) {
        throw const LocalAgentFailure('incompatible');
      }
    } catch (_) {
      _disconnect(process, null);
      rethrow;
    }
  }

  Future<({String identity, String mode})> capabilities(String path) async {
    final result = await request('capabilities', {'workspace': path});
    if (result
        case {
          'workspaceIdentity': final String identity,
          'commandMode': final String mode,
        }
        when identity.isNotEmpty && (mode == 'shell' || mode == 'none')) {
      return (identity: identity, mode: mode);
    }
    throw const LocalAgentFailure('incompatible');
  }

  void _write(Process process, String method, String id, LocalPayload params) {
    final line = jsonEncode({'id': id, 'method': method, 'params': params});
    process.stdin.add(utf8.encode('$line\n'));
  }

  void _receive(LocalPayload data) {
    switch (data['event']) {
      case 'modelRequest':
        final transport =
            _models ?? (throw const LocalAgentFailure('model_auth'));
        transport.start(
          data['callId'] as String,
          data['request'] as LocalPayload,
        );
        return;
      case 'modelCancel':
        _models?.cancel(data['callId'] as String);
        return;
    }
    if (data['event'] is String) {
      _events.add(data);
      return;
    }
    final reply = _pending.remove(data['id']);
    if (reply == null) return;
    if (data case {'error': {'code': final String code}}) {
      reply.completeError(LocalAgentFailure(code));
    } else if (data case {'result': final LocalPayload result}) {
      reply.complete(result);
    } else {
      reply.completeError(const LocalAgentFailure('incompatible'));
    }
  }

  Future<LocalPayload> request(
    String method, [
    LocalPayload params = const {},
  ]) async {
    final process = _process;
    if (process == null) throw const LocalAgentFailure('disconnected');
    final id = (++_nextId).toString();
    final pending = Completer<LocalPayload>();
    _pending[id] = pending;
    try {
      _write(process, method, id, params);
    } catch (_) {
      _disconnect(process);
    }
    // The owning conversation limits how long the UI waits for a summary.
    // Keep its reply correlated until it arrives or the pipe actually closes.
    if (method == 'compact') return pending.future;
    return pending.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () {
        if (method == 'capabilities') {
          _pending.remove(id);
        } else {
          _disconnect(process, 'timeout');
        }
        throw const LocalAgentFailure('timeout');
      },
    );
  }

  Future<void> disconnect({bool notify = true}) async {
    if (_process case final process?) {
      _disconnect(process, notify ? 'disconnected' : null);
    }
    await _stopping;
  }

  void _disconnect(Process process, [String? code = 'disconnected']) {
    if (!identical(process, _process)) return;
    _process = null;
    _models?.dispose();
    _models = null;
    for (final request in _pending.values) {
      request.completeError(LocalAgentFailure(code ?? 'disconnected'));
    }
    _pending.clear();
    if (!_disposed && code != null) {
      _events.add({'event': 'disconnected', 'code': code});
    }
    _stopping = _stop(process);
  }

  Future<void> _stop(Process process) async {
    // EOF tells the helper to deny pending approvals and cancel active work.
    try {
      await process.stdin.close().timeout(const Duration(seconds: 1));
      await process.exitCode.timeout(const Duration(seconds: 3));
    } catch (_) {
      process.kill();
    }
  }

  void dispose() {
    _disposed = true;
    unawaited(disconnect());
    unawaited(_events.close());
  }
}
