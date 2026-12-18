import 'package:dio/dio.dart';
import 'package:dontsapp_client/data/api_client.dart';
import 'package:dontsapp_client/data/session.dart';

const subscriptionsPath = '/api/v1/subscriptions';
const firstArticleTitle = '一次请求为什么执行了两遍？';

class SubscriptionsFixture {
  SubscriptionsFixture({int articles = 16, this.pageSize}) {
    for (var i = 0; i < articles; i++) {
      final seen = DateTime.now()
          .subtract(Duration(minutes: i + 15))
          .toUtc()
          .toIso8601String();
      rows.add({
        'id': 'entry-$i',
        'sourceId': 'source-1',
        'sourceTitle': '工程手记',
        'title': i == 0 ? firstArticleTitle : '工程手记第 ${i + 1} 篇文章',
        'author': '林舟',
        'url': 'https://source.example/article-$i',
        'publishedAt': seen,
        'discoveredAt': seen,
        'preview': '用户只点了一次保存，数据库里却多了两条记录。',
        'contentKind': 'body',
        'read': false,
        'starred': false,
        'captureId': null,
        'captureTrashed': false,
      });
    }
    dio.interceptors.add(InterceptorsWrapper(onRequest: _respond));
  }

  final int? pageSize;
  final dio = Dio();
  final rows = <Map<String, dynamic>>[];
  final groups = <Map<String, dynamic>>[];
  final requests = <RequestOptions>[];
  final batchIds = <String>{};
  bool summaryOnly = false, failExtract = false, loseSaveResponse = false;
  bool archived = false;
  String? groupId;

  ApiClient get client => ApiClient(
    origin: Uri.parse('https://fixture.invalid'),
    bearer: () => 'fixture-token',
    dio: dio,
  );

  SessionController get session => SessionController(
    origin: Uri.parse('https://fixture.invalid'),
    store: _FixtureStore(),
    dio: dio,
  );

  Map<String, dynamic> get source => {
    'id': 'source-1',
    'title': '工程手记',
    'feedUrl': 'https://source.example/feed.xml',
    'siteUrl': 'https://source.example',
    'groupId': groupId,
    'active': !archived,
    'unreadCount': rows.where((row) => row['read'] == false).length,
    'lastSuccessAt': '2026-12-13T01:30:00Z',
    'lastError': null,
    'refreshing': false,
  };

  Map<String, dynamic> _detail(
    Map<String, dynamic> row, {
    bool extracted = false,
  }) => {
    'entry': {...row},
    'version': 'version-1',
    'contentKind': summaryOnly ? 'summary' : 'body',
    'extractedMarkdown': extracted ? '提取到的正文' : null,
    'markdown': summaryOnly ? '这是一段来源摘要。' : articleMarkdown,
  };

  static final articleMarkdown = [
    '用户只点了一次保存，数据库里却多了两条记录。我们最先怀疑的是按钮，直到把浏览器的日志和服务端的时间线放在一起。',
    '## 消失的那次响应',
    '第一次请求已经写入数据库。就在服务端准备回信的时候，手机从无线网络切到了移动网络。客户端一直没能收到那句「已保存」。',
    '![响应丢失](https://tracking.invalid/pixel.png)',
    '三秒后，同一份内容又被送了一遍。对服务端来说，这是一条完全合法的新请求。',
    '## 给每次保存一个编号',
    '我们把生成编号的时机挪到了用户点击保存的那一刻。无论手机重试几次，**同一次保存始终带着同一个编号**。',
    '后来再做断网测试时，两条请求还会出现在日志里。这一次，数据库里只留下了一条记录。',
    for (var i = 0; i < 14; i++) '第 ${i + 1} 段。把浏览器的日志和服务端的时间线放在一起。',
    '[非法](javascript:alert%281%29) [外链](https://source.example/more)',
  ].join('\n\n');

  void _respond(RequestOptions request, RequestInterceptorHandler handler) {
    requests.add(request);
    final path = request.uri.path;
    final method = request.method;
    final body = request.data as Map<String, dynamic>? ?? {};
    Object? data;
    var status = 200;
    var code = 'success';
    if (path.startsWith('$subscriptionsPath/entries/')) {
      final tail = path
          .substring('$subscriptionsPath/entries/'.length)
          .split('/');
      final row = rows.firstWhere((row) => row['id'] == tail.first);
      if (tail.last == 'extract') {
        if (failExtract) {
          status = 504;
          code = 'upstream_timeout';
        } else {
          data = _detail(row, extracted: true);
        }
      } else if (tail.last == 'save') {
        row['captureId'] = 'capture-1';
        data = {'captureId': 'capture-1', 'trashed': false};
        if (loseSaveResponse) {
          status = 504;
          code = 'upstream_timeout';
        }
      } else if (method == 'PATCH') {
        row.addAll(body);
        data = {...row};
      } else {
        data = _detail(row);
      }
    } else if (path == '$subscriptionsPath/entries') {
      final query = request.queryParameters;
      final cursor = query['cursor'];
      final start = cursor == null
          ? 0
          : rows.indexWhere((row) => row['id'] == cursor) + 1;
      Iterable<Map<String, dynamic>> visible = rows.skip(start);
      if ((query['archived'] == true) != archived &&
          query['view'] != 'starred') {
        visible = const [];
      }
      if (query['view'] == 'unread') {
        visible = visible.where((row) => row['read'] == false);
      }
      if (query['view'] == 'starred') {
        visible = visible.where((row) => row['starred'] == true);
      }
      if (query['groupId'] != null && query['groupId'] != groupId) {
        visible = const [];
      }
      final limit = pageSize;
      final items = limit == null
          ? visible.toList()
          : visible.take(limit + 1).toList();
      final hasMore = limit != null && items.length > limit;
      if (hasMore) items.removeLast();
      data = {
        'items': [
          for (final row in items) {...row},
        ],
        'nextCursor': hasMore ? items.last['id'] : null,
      };
    } else if (path == '$subscriptionsPath/discover') {
      data = {
        'candidates': [
          {
            'title': '工程手记',
            'siteUrl': 'https://source.example',
            'feedUrl': source['feedUrl'],
            'recentTitles': [firstArticleTitle],
          },
          {
            'title': '备用来源',
            'siteUrl': null,
            'feedUrl': 'https://source.example/atom',
            'recentTitles': <String>[],
          },
        ],
      };
    } else if (path == '$subscriptionsPath/sources') {
      groupId = body['groupId'] as String?;
      archived = false;
      data = source;
    } else if (path == '$subscriptionsPath/sources/source-1') {
      if (method == 'PATCH') {
        if (body.length != 1 ||
            (!body.containsKey('groupId') && !body.containsKey('active'))) {
          status = 400;
          code = 'invalid_source_patch';
        } else if (body.containsKey('groupId')) {
          groupId = body['groupId'] as String?;
        } else {
          archived = body['active'] == false;
        }
      }
      data = source;
    } else if (path == '$subscriptionsPath/groups') {
      final group = {'id': 'group-1', 'name': body['name']};
      groups.add(group);
      data = group;
    } else if (path == '$subscriptionsPath/read-batches') {
      batchIds
        ..clear()
        ..addAll(
          rows
              .where((row) => row['read'] == false)
              .map((row) => row['id'] as String),
        );
      data = {'id': 'batch-1', 'count': batchIds.length};
    } else if (path.startsWith('$subscriptionsPath/read-batches/batch-1/')) {
      for (final row in rows.where((row) => batchIds.contains(row['id']))) {
        row['read'] = path.endsWith('/apply');
      }
      data = {'count': batchIds.length};
    } else {
      data = switch (path) {
        subscriptionsPath => {
          'sources': [source],
          'groups': groups,
        },
        '$subscriptionsPath/refresh' => {'count': 1},
        '/api/v1/auth/me' => {
          'id': 'fixture-owner',
          'displayName': '林舟',
          'email': 'lin@example.test',
        },
        '/api/v1/navigation' => {'recent': <Object>[], 'favorites': <Object>[]},
        '/api/v1/documents/doc-draft' => {
          'id': 'doc-draft',
          'title': '订阅切换测试文档',
          'revision': 1,
          'content': {
            'schemaVersion': 4,
            'editor': {
              'type': 'doc',
              'content': [
                {
                  'type': 'paragraph',
                  'attrs': {'blockId': 'draft-block'},
                },
              ],
            },
          },
        },
        '/api/v1/captures' => {'items': []},
        '/api/v1/captures/stats' => {'total': 0},
        '/api/v1/agent/approval-settings' => {'defaultMode': 'default'},
        '/api/v1/settings/preferences' => {
          'theme': 'system',
          'documentFont': 'sans',
          'documentWidth': 'standard',
        },
        _ => <Object>[],
      };
    }
    handler.resolve(
      Response(
        requestOptions: request,
        statusCode: status,
        data: {'code': code, 'data': data},
      ),
    );
  }
}

class _FixtureStore implements SessionStore {
  @override
  Future<void> delete(String origin) async {}
  @override
  Future<String?> read(String origin) async => 'fixture-token';
  @override
  Future<void> write(String origin, String token) async {}
}
