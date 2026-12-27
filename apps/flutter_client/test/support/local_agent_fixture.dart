import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:dontsapp_client/features/agent/agent_submission_store.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_controller.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_process.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_storage.dart';

/// The controller uses its real UTF-8 JSON line codec. Only the other end
/// of the pipes is simulated, allowing CI without native macOS executables.
class LocalAgentTestPipe implements Process {
  LocalAgentTestPipe(void Function(LocalPayload) receive) {
    _input.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) => receive(jsonDecode(line) as LocalPayload),
          onDone: finish,
        );
  }
  final _input = StreamController<List<int>>();
  final _output = StreamController<List<int>>();
  final _exit = Completer<int>();
  @override
  late final stdin = IOSink(_input.sink);
  @override
  Stream<List<int>> get stdout => _output.stream;
  @override
  Stream<List<int>> get stderr => const Stream.empty();
  @override
  Future<int> get exitCode => _exit.future;
  @override
  int get pid => 1;
  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    finish();
    return true;
  }

  void finish() {
    if (_exit.isCompleted) return;
    _exit.complete(0);
    unawaited(_output.close());
  }

  void emit(LocalPayload value) {
    final bytes = utf8.encode('${jsonEncode(value)}\n');
    final split = bytes.indexWhere((byte) => byte >= 128) + 1;
    if (split > 0) _output.add(bytes.sublist(0, split));
    _output.add(bytes.sublist(split));
  }
}

enum LocalAgentReplyLoss { beforeCommit, afterCommit }

/// Desktop v5 carries the frozen model, permissions and structured receipts
/// on every assistant message, including turns with no tool activity.
const localTurnDetails = <String, dynamic>{
  'provider': 'openai',
  'model': 'demo',
  'access': 'read',
  'requests': 0,
  'settled': 0,
  'steps': <LocalPayload>[],
  'effects': <LocalPayload>[],
  'children': <LocalPayload>[],
};

class LocalAgentFixture {
  final conversations = <String, LocalPayload>{};
  final opened = <String>[];
  final sends = <LocalPayload>[];
  final history = <LocalPayload>[];
  final compactions = <LocalPayload>[];
  Completer<void>? waitForHistory;
  Completer<void>? waitForCompaction;
  String? compactFailure;
  String? historyFailure;
  final decisions = <LocalPayload>[];
  final cancellations = <LocalPayload>[];
  LocalPayload? wakeBeforeAcceptance;
  final stoppedChildren = <LocalPayload>[];
  final instructions = <LocalPayload>[];
  final resumes = <LocalPayload>[];
  FutureOr<LocalPayload> Function()? onResume;
  String? resumeFailure;
  LocalPayload Function(LocalPayload)? onStop;
  final processes = <LocalAgentTestPipe>[];
  LocalAgentReplyLoss? drop;
  String commandMode = 'none';
  LocalPayload Function(LocalPayload)? onMemory;
  String workspaceIdentity = 'directory-1';
  String? probeFailure;
  LocalAgentTestPipe get pipe => processes.last;

  LocalAgentController start(LocalAgentStorage storage) => LocalAgentController(
    storage,
    process: LocalAgentProcess(
      storage.scope,
      launch: (scope) async {
        expect(scope, storage.scope);
        processes.add(LocalAgentTestPipe(_receive));
        return pipe;
      },
    ),
  );

  void _receive(LocalPayload request) {
    final params = request['params'] as LocalPayload;
    final id = params['conversationId'];
    void reply([LocalPayload result = const {}]) =>
        pipe.emit({'id': request['id'], 'result': result});
    void reject(String code) => pipe.emit({
      'id': request['id'],
      'error': {'code': code},
    });
    switch (request['method']) {
      case 'hello':
        reply({'version': 5});
      case 'memory':
        reply(onMemory!(params));
      case 'list':
        reply({
          'conversations': [
            for (final item in conversations.values)
              {
                'id': item['id'],
                'title': item['title'],
                'workspace': item['workspace'],
                'updatedAt': item['updatedAt'],
                'attention': ?item['attention'],
                'unavailable': ?item['unavailable'],
              },
          ],
        });
      case 'get':
      case 'history':
        final conversation = conversations[id]!;
        final get = request['method'] == 'get';
        if (get) opened.add(id as String);
        final all = (conversation['messages'] as List).cast<LocalPayload>();
        final operations = all
            .map((message) => message['operationId'])
            .toSet()
            .toList();
        final end = get
            ? operations.length
            : operations.indexOf(params['beforeOperationId']);
        if (end < 0) return reject('not_found');
        final start = end > 30 ? end - 30 : 0;
        final page = operations.sublist(start, end).toSet();
        final result = {
          if (get) ...conversation,
          'messages': all
              .where((m) => page.contains(m['operationId']))
              .toList(),
          'beforeOperationId': start == 0 ? null : operations[start],
          if (params.containsKey('pendingOperationId'))
            'accepted': all.any(
              (m) =>
                  m['role'] == 'user' &&
                  m['operationId'] == params['pendingOperationId'] &&
                  m['text'] == params['pendingText'],
            ),
        };
        if (!get) {
          history.add(params);
          if (historyFailure case final code?) return reject(code);
          if (waitForHistory case final deferred?) {
            unawaited(deferred.future.then((_) => reply(result)));
            return;
          }
        }
        reply(result);
      case 'compact':
        compactions.add(params);
        if (compactFailure case final code?) return reject(code);
        final result = {
          'operationId': params['operationId'],
          'compactedTurns': 21,
          'summaryChars': 320,
          'sourceChars': 8300,
          'summary': '已保留原始要求。',
          'contextUsage': {
            'usedTokens': 12000,
            'meterMaxTokens': 100000,
            'canCompact': true,
          },
        };
        if (waitForCompaction case final deferred?) {
          unawaited(deferred.future.then((_) => reply(result)));
          return;
        }
        reply(result);
      case 'capabilities':
        if (probeFailure case final code?) {
          reject(code);
          return;
        }
        reply({
          'commandMode': commandMode,
          'workspaceIdentity': workspaceIdentity,
        });
      case 'send':
        expect(params['access'], isIn(['read', 'edit', 'execute']));
        if (params['access'] == 'execute') {
          expect(params['commandMode'], 'shell');
        } else {
          expect(params.containsKey('commandMode'), isFalse);
        }
        sends.add(params);
        if (wakeBeforeAcceptance case final LocalPayload wake?) {
          wakeBeforeAcceptance = null;
          pipe.emit({...wake, 'event': 'wake'});
          reject('busy');
          return;
        }
        if (params['workspace'] != null &&
            params['workspaceIdentity'] != workspaceIdentity) {
          reject('workspace_mismatch');
          return;
        }
        _text = '';
        final failure = drop;
        drop = null;
        if (failure == LocalAgentReplyLoss.beforeCommit) {
          pipe.finish();
          return;
        }
        final thread = conversations.putIfAbsent(
          id as String,
          () => {
            'id': id,
            'workspace': params['workspace'],
            if (params['workspace'] != null)
              'workspaceIdentity': params['workspaceIdentity'],
            'updatedAt': DateTime.now().millisecondsSinceEpoch,
            'title': params['text'],
            'messages': <LocalPayload>[],
            'children': <LocalPayload>[],
          },
        );
        (thread['messages'] as List).add({
          'role': 'user',
          'taskId': 'task-${sends.length}',
          'text': params['text'],
          'operationId': params['operationId'],
          'status': 'completed',
        });
        thread['status'] = 'unknown';
        if (failure == LocalAgentReplyLoss.afterCommit) {
          pipe.finish();
          return;
        }
        reply({'taskId': 'task-${sends.length}'});
      case 'steerChild':
        instructions.add(params);
        reply();
      case 'resume':
        resumes.add(params);
        if (resumeFailure case final code?) {
          reject(code);
          return;
        }
        unawaited(
          Future.sync(onResume!).then((receipt) {
            if (receipt['taskIds'] != null) {
              conversations[id]!['resumable'] = false;
            }
            reply(receipt);
          }),
        );
      case 'cancelChild':
        stoppedChildren.add(params);
        reply(onStop?.call(params) ?? const {});
      case 'decide':
        decisions.add(params);
        reply();
      case 'cancel':
        cancellations.add(params);
        if (onStop case final handler?) {
          reply(handler(params));
          return;
        }
        reply();
        pipe.emit({
          ...params,
          ...localTurnDetails,
          'event': 'done',
          'status': 'cancelled',
          'text': _text,
        });
      case 'delete':
        conversations.remove(id);
        reply();
      default:
        fail('Unexpected method');
    }
  }

  String _text = '';
  void event(String event, LocalPayload fields) {
    final sent = sends.last;
    if (event == 'delta') _text += fields['text'] as String;
    if (event == 'reset') _text = fields['text'] as String;
    final message = {
      'operationId': sent['operationId'],
      if (event == 'done') ...{
        ...localTurnDetails,
        'text': _text,
        'taskId': 'task-${sends.length}',
        'provider': sent['provider'],
        'model': sent['model'],
        'access': sent['access'],
        'commandMode': ?sent['commandMode'],
      },
      ...fields,
    };
    if (event == 'done') {
      final thread = conversations[sent['conversationId']]!;
      thread['status'] = 'idle';
      (thread['messages'] as List).add({'role': 'assistant', ...message});
    }
    pipe.emit({
      'event': event,
      'conversationId': sent['conversationId'],
      'taskId': 'task-${sends.length}',
      ...message,
    });
  }
}

class LocalAgentMemoryOutbox implements AgentSubmissionStore {
  final values = <String, LocalPayload>{};
  bool failCleanup = false;
  @override
  Future<List<LocalPayload>> list(
    String origin,
    String owner,
    String conversation,
  ) async => values.values.toList();
  @override
  Future<void> write(
    String origin,
    String owner,
    String conversation,
    LocalPayload body,
  ) async {
    expect(jsonEncode(body), isNot(contains('test-secret')));
    values[body['operationId'] as String] = body;
  }

  @override
  Future<void> remove(
    String origin,
    String owner,
    String conversation,
    String operationId,
  ) async {
    if (failCleanup) throw const FileSystemException();
    values.remove(operationId);
  }
}
