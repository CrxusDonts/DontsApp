import 'package:dio/dio.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dontsapp_client/data/api_client.dart';
import 'package:dontsapp_client/features/settings/trash_settings.dart';

class TrashApi extends ApiClient {
  TrashApi() : super(origin: Uri.parse('https://example.com'));
  final calls = <String>[];
  Object? body;
  Object? nextResponse;
  bool failRestore = false;
  @override
  Future<Object?> get(
    String path, {
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    calls.add('$path:${query?['cursor'] ?? query?['page'] ?? ''}');
    if (nextResponse case final value?) {
      nextResponse = null;
      return value;
    }
    if (path == '/api/v1/trash') {
      return {
        'items': [
          {'id': 'doc', 'title': '页面甲', 'revision': 7, 'trashedAt': '2026'},
        ],
        'page': 1,
        'pageSize': 50,
        'total': 1,
      };
    }
    return {
      'items': query?['cursor'] == null
          ? [
              {
                'id': 'cap',
                'title': null,
                'displayTitle': '收集甲',
                'trashedAt': '2026',
              },
            ]
          : [],
      'nextCursor': query?['cursor'] == null ? 'next' : null,
    };
  }

  @override
  Future<Object?> post(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    calls.add(path);
    body = data;
    if (failRestore) throw StateError('internal details');
    return {};
  }

  @override
  Future<Object?> delete(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    calls.add('DELETE:$path');
    return null;
  }
}

void main() {
  testWidgets('trash retries the failed page without exposing raw exceptions', (
    tester,
  ) async {
    final api = TrashApi()..nextResponse = [];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TrashSettings(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('回收站加载失败，请重试。'), findsOneWidget);
    expect(find.textContaining('subtype'), findsNothing);
    expect(find.text('回收站为空'), findsNothing);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('页面甲'), findsOneWidget);

    api.failRestore = true;
    await tester.tap(find.text('恢复').first);
    await tester.pumpAndSettle();
    expect(find.text('未能确认恢复结果，请刷新列表核对。'), findsOneWidget);
    expect(find.textContaining('internal details'), findsNothing);
    await tester.tap(find.text('刷新列表'));
    await tester.pumpAndSettle();
    expect(api.calls.where((call) => call.endsWith('/restore')), hasLength(1));
    expect(api.calls.last, '/api/v1/trash:1');

    await tester.tap(find.text('收集').last);
    await tester.pumpAndSettle();
    api.nextResponse = {
      'items': [
        {'id': 'bad', 'title': '无效数据'},
      ],
      'nextCursor': 10,
    };
    await tester.tap(find.text('加载更多'));
    await tester.pumpAndSettle();
    expect(find.text('无法加载更多项目，请重试。'), findsOneWidget);
    expect(find.text('收集甲'), findsOneWidget);
    expect(find.text('无效数据'), findsNothing);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(api.calls.last, '/api/v1/captures:next');
    expect(find.text('收集甲'), findsOneWidget);
    expect(find.text('重试'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lists and restores pages and captures with their own contracts', (
    tester,
  ) async {
    final api = TrashApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TrashSettings(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('页面甲'), findsOneWidget);
    await tester.tap(find.text('恢复').first);
    await tester.pumpAndSettle();
    expect(api.calls, contains('/api/v1/trash/doc/restore'));
    expect(api.body, {'baseRevision': 7});
    await tester.tap(find.text('收集').last);
    await tester.pumpAndSettle();
    expect(find.text('收集甲'), findsOneWidget);
    await tester.tap(find.text('加载更多'));
    await tester.pumpAndSettle();
    expect(api.calls, contains('/api/v1/captures:next'));
    await tester.tap(find.text('恢复').first);
    await tester.pumpAndSettle();
    expect(api.calls, contains('/api/v1/captures/cap/restore'));
    expect(api.body, isNull);

    // Toggling back to 页面 and then to 收集 reuses cached lists with zero refetch.
    final callsBeforeToggle = api.calls.length;
    await tester.tap(find.text('页面').last);
    await tester.pump();
    expect(find.text('页面甲'), findsOneWidget);
    expect(api.calls.length, callsBeforeToggle);
    await tester.tap(find.text('收集').last);
    await tester.pump();
    expect(find.text('收集甲'), findsOneWidget);
    expect(api.calls.length, callsBeforeToggle);
  });

  testWidgets(
    'permanently deletes pages and captures after confirmation on mobile width',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final api = TrashApi();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: TrashSettings(api: api)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('trash-delete-doc')));
      await tester.pumpAndSettle();
      expect(find.text('永久删除'), findsAtLeastNWidgets(1));
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(api.calls.where((c) => c.startsWith('DELETE:')), isEmpty);

      await tester.tap(find.byKey(const ValueKey('trash-delete-doc')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认永久删除'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('DELETE:/api/v1/trash/doc'));

      await tester.tap(find.text('收集').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('trash-delete-cap')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认永久删除'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('DELETE:/api/v1/captures/cap'));
      expect(tester.takeException(), isNull);
    },
  );
}
