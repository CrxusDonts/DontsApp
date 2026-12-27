import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dontsapp_client/data/api_client.dart';
import 'package:dontsapp_client/features/agent/agent_submission_store.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_controller.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_process.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/local_agent_fixture.dart';

// A test binding normally blocks all networking. Use only ephemeral loopback
// services, including the opt-in paid check against our isolated Java server.
class _LoopbackHttp extends HttpOverrides {}

void main() {
  test('并行推理只走登录服务，流截断、取消和换账号均不重发或误派工具', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final origin = Uri.parse('http://127.0.0.1:${server.port}');
    var token = 'scope-a';
    final api = ApiClient(origin: origin, bearer: () => token);
    final replies = <String, List<LocalPayload>>{};
    final pipeReady = Completer<void>();
    final approved = Completer<void>();
    final interrupted = Completer<void>();
    final switched = Completer<void>();
    final cancelled = Completer<void>();
    final release = Completer<void>();
    final requests = <String>[];
    final events = <LocalPayload>[];
    late final LocalAgentTestPipe pipe;
    pipe = LocalAgentTestPipe((line) {
      expect(jsonEncode(line), isNot(contains('scope-')));
      if (line['method'] == 'hello') {
        pipe.emit({
          'id': line['id'],
          'result': {'version': 6},
        });
        return;
      }
      expect(line['method'], 'modelFrame');
      final params = line['params'] as LocalPayload;
      final id = params['callId'] as String;
      final data = jsonDecode(params['data'] as String) as LocalPayload;
      (replies[id] ??= []).add(data);
      if (data['type'] != 'chunk') {
        switch (id) {
          case 'complete':
            approved.complete();
          case 'cut':
            interrupted.complete();
          case 'stale':
            switched.complete();
          default:
            fail('取消的模型请求不得收到终态');
        }
      } else if (id == 'cancel') {
        pipe.emit({'event': 'modelCancel', 'callId': id});
        cancelled.complete();
      }
    });
    final process = LocalAgentProcess(
      'isolated',
      api: api,
      launch: (_) async => pipe,
    );
    final subscription = process.events.listen(events.add);
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      await subscription.cancel();
      await process.disconnect();
      process.dispose();
      await server.close(force: true);
    });
    server.listen((request) async {
      expect(request.method, 'POST');
      expect(request.uri.toString(), '/api/v1/agent/model-invocations');
      expect(request.headers.value('Authorization'), 'Bearer scope-a');
      expect(request.headers.value('Accept'), 'text/event-stream');
      final raw = await utf8.decoder.bind(request).join();
      expect(raw, isNot(contains('scope-')));
      final id = (jsonDecode(raw) as LocalPayload)['version'] as String;
      requests.add(id);
      final response = request.response;
      response.headers.contentType = ContentType('text', 'event-stream');
      response.bufferOutput = false;
      try {
        if (id == 'cancel') {
          response.write('data: {"type":"chunk"}\n\n');
          await response.flush();
          await release.future;
        } else if (id == 'cut') {
          response.write(
            'data: {"type":"chunk","chunk":{"content":[{"kind":"call"}]}}\n\n',
          );
          return;
        } else {
          final bytes = utf8.encode(
            ':keepalive\r\n\r\ndata: {"type":"chunk","chunk":{"id":"中文"}}\r\n\r\n',
          );
          final split = bytes.indexWhere((value) => value > 127) + 1;
          response.add(bytes.sublist(0, split));
          await response.flush();
          response.add(bytes.sublist(split));
        }
        response.write('data: {"type":"complete"}\n\n');
      } finally {
        await response.close();
        if (requests.length == 3 && !pipeReady.isCompleted) {
          pipeReady.complete();
        }
      }
    });
    void generate(String id) => pipe.emit({
      'event': 'modelRequest',
      'callId': id,
      'request': {'version': id},
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      await process.connect();
      generate('complete');
      generate('cut');
      generate('cancel');
      await Future.wait([
        approved.future,
        interrupted.future,
        cancelled.future,
      ]);
      token = 'scope-b';
      generate('stale');
      await switched.future;
      release.complete();
      await pipeReady.future;
      expect(requests, unorderedEquals(['complete', 'cut', 'cancel']));
      expect(replies['complete']!.first['chunk']['id'], '中文');
      expect(replies['complete']!.last['type'], 'complete');
      expect(replies['cancel'], hasLength(1));
      expect(replies['cut']!.last['failure']['code'], 'model_unavailable');
      expect(replies['stale']!.single['failure']['code'], 'model_auth');
      expect(events, isEmpty, reason: '模型上下文与输出不得暴露在 UI 事件总线上');
    }, _LoopbackHttp());
  });

  if (const bool.hasEnvironment('DONTS_AGENT_EXECUTABLE') &&
      Platform.environment.containsKey('DONTS_TEST_MODEL_PORT')) {
    test('真实 Flutter 客户端用账号默认模型读取临时项目，重开显示用量与原对话', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      FlutterSecureStorage.setMockInitialValues({});
      final token = Platform.environment['DONTS_TEST_DEVICE_SESSION']!;
      final port = int.parse(Platform.environment['DONTS_TEST_MODEL_PORT']!);
      await HttpOverrides.runWithHttpOverrides(() async {
        final api = ApiClient(
          origin: Uri.http('127.0.0.1:$port'),
          bearer: () => token,
        );
        final root = await Directory.systemTemp.createTemp('donts-account-');
        final project = await Directory('${root.path}/project').create();
        final proof = 'CEDAR-${DateTime.now().microsecondsSinceEpoch}';
        await File('${project.path}/note.txt').writeAsString(proof);
        final storage = LocalAgentStorage(
          api.origin,
          'isolated',
          outbox: LocalAgentSubmissionStore(supportDirectory: () async => root),
        );
        final process = LocalAgentProcess(
          storage.scope,
          api: api,
          supportDirectory: () async => root,
        );
        final vm = LocalAgentController(storage, api: api, process: process);
        try {
          await vm.connect();
          await vm.models.load();
          expect(vm.ready, isTrue, reason: vm.error?.code);
          expect(vm.choice.selectedId, isNotNull);
          await vm.chooseWorkspace(pick: () async => project.path);
          final id = vm.current.id;
          final completion = process.events.firstWhere(
            (e) => e['event'] == 'done',
          );
          vm.current.draft = '请读取项目根目录的 note.txt 文件，只回答其中的完整代号。';
          await vm.send();
          expect(vm.error, isNull, reason: vm.error?.code);
          final result = await completion.timeout(const Duration(seconds: 150));
          expect(
            result['status'],
            'completed',
            reason: result['code'] as String?,
          );
          expect(result['requests'], greaterThanOrEqualTo(2));
          expect(result['settled'], result['requests']);
          expect(vm.current.messages.last.text.contains(proof), isTrue);
          final version = vm.current.model!.version;
          await process.disconnect();
          await vm.connect();
          await vm.select(id);
          expect(vm.current.messages.last.text.contains(proof), isTrue);
          expect(vm.current.model!.version, version);
          expect(vm.current.messages, hasLength(2));
        } finally {
          vm.dispose();
          await process.disconnect();
          await root.delete(recursive: true);
        }
      }, _LoopbackHttp());
    }, timeout: const Timeout(Duration(minutes: 4)));
  }
}
