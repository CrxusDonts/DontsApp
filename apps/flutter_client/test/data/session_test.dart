import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dontsapp_client/data/api_client.dart';
import 'package:dontsapp_client/data/session.dart';
import 'package:dontsapp_client/features/agent/agent_workspace_cache.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStore implements SessionStore {
  String? token = 'old-token';
  @override
  Future<String?> read(String origin) async => token;
  @override
  Future<void> write(String origin, String token) async => this.token = token;
  @override
  Future<void> delete(String origin) async => token = null;
}

void main() {
  test('expired credentials keep the current workspace and require the same account', () async {
    final dio = Dio();
    final store = _MemoryStore();
    var nextOwner = 'different-user';
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final path = options.uri.path;
          final value = switch (path) {
            '/api/v1/auth/me' => {
              'id': 'owner-1',
              'email': 'writer@example.test',
            },
            '/api/v1/auth/login' => {
              'token': 'new-token',
              'tokenType': 'Bearer',
              'user': {'id': nextOwner, 'email': 'writer@example.test'},
            },
            _ => null,
          };
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: value == null ? 401 : 200,
              data: {
                'code': value == null ? 'unauthenticated' : 'success',
                'data': value,
              },
            ),
          );
        },
      ),
    );
    final session = SessionController(
      origin: Uri.parse('https://fixture.invalid'),
      store: store,
      dio: dio,
    );
    await session.restore();
    expect(session.account?.id, 'owner-1');
    await expectLater(
      session.api.get('/api/v1/document-tree'),
      throwsA(isA<ApiException>()),
    );
    expect(session.account?.id, 'owner-1');
    expect(session.reauthenticationRequired, isTrue);
    await session.signIn('writer@example.test', 'fixture-password');
    expect(session.reauthenticationRequired, isTrue);
    expect(store.token, isNull);
    nextOwner = 'owner-1';
    await session.signIn('writer@example.test', 'fixture-password');
    expect(session.reauthenticationRequired, isFalse);
    expect(store.token, 'new-token');
  });

  test('signOut, invalidation, and account switch clear private asset cache and reject stale writes', () async {
    final dio = Dio();
    final store = _MemoryStore();
    var currentUser = 'owner-1';
    var forceUnauthorized = false;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final path = options.uri.path;
          if (forceUnauthorized && path == '/api/v1/document-tree') {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 401,
                data: {'code': 'unauthenticated', 'data': null},
              ),
            );
            return;
          }
          final value = switch (path) {
            '/api/v1/auth/me' => {
              'id': currentUser,
              'email': '$currentUser@example.test',
            },
            '/api/v1/auth/login' => {
              'token': 'token-$currentUser',
              'tokenType': 'Bearer',
              'user': {'id': currentUser, 'email': '$currentUser@example.test'},
            },
            '/api/v1/auth/logout' => {'ok': true},
            '/api/v1/application' => {'webOrigin': 'https://web.example.test'},
            _ => {'ok': true},
          };
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'code': 'success', 'data': value},
            ),
          );
        },
      ),
    );

    final session = SessionController(
      origin: Uri.parse('https://fixture.invalid'),
      store: store,
      dio: dio,
    );
    await session.restore();
    final cache = AgentAssetMemoryCache.forApi(session.api);
    final secretBytes = Uint8List.fromList([1, 2, 3, 4]);
    final preSignOutEpoch = cache.epoch;
    cache.put('private-asset', secretBytes);
    await AgentAssetMemoryCache.readWebOrigin(session.api);
    expect(cache.get('private-asset'), same(secretBytes));
    expect(AgentAssetMemoryCache.peekWebOrigin(session.api), isNotNull);

    // 1. Explicit signOut clears cached bytes + web origin and bumps epoch.
    await session.signOut();
    expect(cache.get('private-asset'), isNull);
    expect(AgentAssetMemoryCache.peekWebOrigin(session.api), isNull);
    expect(cache.epoch, greaterThan(preSignOutEpoch));
    // Stale in-flight read using pre-sign-out epoch cannot repopulate cache.
    cache.put('private-asset', secretBytes, expectedEpoch: preSignOutEpoch);
    expect(cache.get('private-asset'), isNull);

    // 2. Sign in as second account also clears any pre-existing cache entries.
    cache.put('stray-asset', secretBytes);
    currentUser = 'owner-2';
    await session.signIn('owner-2@example.test', 'fixture-password');
    expect(session.account?.id, 'owner-2');
    expect(cache.get('stray-asset'), isNull);

    // 3. 401 session invalidation immediately clears cached bytes.
    cache.put('owner-2-asset', secretBytes);
    expect(cache.get('owner-2-asset'), same(secretBytes));
    forceUnauthorized = true;
    await expectLater(
      session.api.get('/api/v1/document-tree'),
      throwsA(isA<ApiException>()),
    );
    expect(session.reauthenticationRequired, isTrue);
    expect(cache.get('owner-2-asset'), isNull);
  });

  test('Account.fromJson trims profile fields, falls back effectiveDisplayName to email prefix, and rejects legacy username JSON', () {
    final full = Account.fromJson({
      'id': 'user-1',
      'email': '  lin@example.test  ',
      'displayName': '  Donts  ',
      'avatarAssetId': '  asset-1  ',
      'createdAt': '2026-12-06T08:00:00Z',
    });
    expect(full.email, 'lin@example.test');
    expect(full.emailLocalPart, 'lin');
    expect(full.displayName, 'Donts');
    expect(full.avatarAssetId, 'asset-1');
    expect(full.createdAt, '2026-12-06T08:00:00Z');
    expect(full.effectiveDisplayName, 'Donts');

    final blank = Account.fromJson({
      'id': 'user-1',
      'email': 'lin@example.test',
      'displayName': '   ',
      'avatarAssetId': '',
      'createdAt': null,
    });
    expect(blank.displayName, isNull);
    expect(blank.avatarAssetId, isNull);
    expect(blank.createdAt, isNull);
    expect(blank.effectiveDisplayName, 'lin');

    expect(
      () => Account.fromJson({'id': 'user-1', 'username': 'owner'}),
      throwsA(isA<ApiException>()),
    );
  });

  test(
    'updateProfile patches requested fields and syncs active session',
    () async {
      final dio = Dio();
      final store = _MemoryStore();
      final patches = <Map<String, Object?>>[];
      var currentDisplayName = 'Donts';
      String? currentAvatarId = 'asset-1';

      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final path = options.uri.path;
            if (path == '/api/v1/auth/me' && options.method == 'GET') {
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 'success',
                    'data': {
                      'id': 'owner-1',
                      'email': 'writer@example.test',
                      'displayName': currentDisplayName,
                      'avatarAssetId': currentAvatarId,
                      'createdAt': '2026-12-06T08:00:00Z',
                    },
                  },
                ),
              );
              return;
            }
            if (path == '/api/v1/auth/me' && options.method == 'PATCH') {
              final body = Map<String, Object?>.from(options.data as Map);
              patches.add(body);
              if (body.containsKey('displayName')) {
                currentDisplayName = (body['displayName'] as String?) ?? '';
              }
              if (body.containsKey('avatarAssetId')) {
                currentAvatarId = body['avatarAssetId'] as String?;
              }
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 'success',
                    'data': {
                      'id': 'owner-1',
                      'email': 'writer@example.test',
                      'displayName': currentDisplayName.isEmpty
                          ? null
                          : currentDisplayName,
                      'avatarAssetId': currentAvatarId,
                      'createdAt': '2026-12-06T08:00:00Z',
                    },
                  },
                ),
              );
              return;
            }
            handler.resolve(Response(requestOptions: options, statusCode: 404));
          },
        ),
      );

      final session = SessionController(
        origin: Uri.parse('https://fixture.invalid'),
        store: store,
        dio: dio,
      );
      await session.restore();
      expect(session.account?.effectiveDisplayName, 'Donts');

      var notifications = 0;
      session.addListener(() => notifications++);

      await session.updateProfile(setDisplayName: true, displayName: 'Alice');
      expect(patches.last, {'displayName': 'Alice'});
      expect(patches.last.containsKey('avatarAssetId'), isFalse);
      expect(session.account?.displayName, 'Alice');
      expect(session.account?.effectiveDisplayName, 'Alice');
      expect(notifications, 1);

      await session.updateProfile(setAvatarAssetId: true, avatarAssetId: null);
      expect(patches.last, {'avatarAssetId': null});
      expect(patches.last.containsKey('displayName'), isFalse);
      expect(session.account?.avatarAssetId, isNull);
      expect(notifications, 2);
    },
  );

  test('changePassword keeps session on 401 invalid_credentials and invalidates on 401 unauthenticated', () async {
    final dio = Dio();
    final store = _MemoryStore();
    var passwordErrorCode = 'invalid_credentials';

    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final path = options.uri.path;
          if (path == '/api/v1/auth/me') {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'code': 'success',
                  'data': {'id': 'owner-1', 'email': 'writer@example.test'},
                },
              ),
            );
            return;
          }
          if (path == '/api/v1/auth/password') {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 401,
                data: {
                  'code': passwordErrorCode,
                  'desc': passwordErrorCode == 'invalid_credentials'
                      ? '邮箱或密码错误'
                      : '请先登录',
                  'data': null,
                },
              ),
            );
            return;
          }
          handler.resolve(Response(requestOptions: options, statusCode: 404));
        },
      ),
    );

    final session = SessionController(
      origin: Uri.parse('https://fixture.invalid'),
      store: store,
      dio: dio,
    );
    await session.restore();

    await expectLater(
      session.changePassword(
        currentPassword: 'wrong-password-123',
        newPassword: 'next-password-1234',
      ),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 401)
            .having((e) => e.code, 'code', 'invalid_credentials'),
      ),
    );
    expect(session.reauthenticationRequired, isFalse);
    expect(store.token, 'old-token');

    passwordErrorCode = 'unauthenticated';
    await expectLater(
      session.changePassword(
        currentPassword: 'old-password-1234',
        newPassword: 'next-password-1234',
      ),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 401)
            .having((e) => e.code, 'code', 'unauthenticated'),
      ),
    );
    expect(session.reauthenticationRequired, isTrue);
    expect(store.token, isNull);
  });
}
