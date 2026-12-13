import 'dart:typed_data';

import 'package:dio/dio.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/data/session.dart';
import 'package:dontsapp_client/features/settings/profile_settings_section.dart';
import 'package:dontsapp_client/features/settings/settings_screen.dart';

class _MemorySessionStore implements SessionStore {
  String? token = 'session-token';

  @override
  Future<String?> read(String origin) async => token;

  @override
  Future<void> write(String origin, String token) async => this.token = token;

  @override
  Future<void> delete(String origin) async => token = null;
}

class _FixtureServer {
  String? displayName = 'Donts';
  String? avatarAssetId;
  String passwordErrorCode = 'invalid_credentials';
  bool rejectPassword = false;
  final List<Map<String, Object?>> profilePatches = <Map<String, Object?>>[];
  final List<Map<String, Object?>> passwordPosts = <Map<String, Object?>>[];

  Future<SessionController> createSession() async {
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final path = options.uri.path;
          if (path == '/api/v1/auth/me' && options.method == 'GET') {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {'code': 'success', 'data': _userPayload()},
              ),
            );
            return;
          }
          if (path == '/api/v1/auth/me' && options.method == 'PATCH') {
            final body = Map<String, Object?>.from(options.data as Map);
            profilePatches.add(body);
            if (body.containsKey('displayName')) {
              displayName = body['displayName'] as String?;
            }
            if (body.containsKey('avatarAssetId')) {
              avatarAssetId = body['avatarAssetId'] as String?;
            }
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {'code': 'success', 'data': _userPayload()},
              ),
            );
            return;
          }
          if (path == '/api/v1/assets/uploads' && options.method == 'POST') {
            final body = Map<String, Object?>.from(options.data as Map);
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'code': 'success',
                  'data': {
                    'status': 'completed',
                    'asset': {
                      'id': 'avatar-asset-1',
                      'fileName': body['fileName'],
                      'size': body['size'],
                      'sha256': body['sha256'],
                    },
                  },
                },
              ),
            );
            return;
          }
          if (path.startsWith('/api/v1/assets/') && path.endsWith('/content')) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 404,
                data: Uint8List(0),
              ),
            );
            return;
          }
          if (path == '/api/v1/auth/password' && options.method == 'POST') {
            final body = Map<String, Object?>.from(options.data as Map);
            passwordPosts.add(body);
            if (rejectPassword) {
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 401,
                  data: {
                    'code': passwordErrorCode,
                    'desc': '邮箱或密码错误',
                    'data': null,
                  },
                ),
              );
              return;
            }
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {'code': 'success', 'data': null},
              ),
            );
            return;
          }
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {
                'code': 'success',
                'data': <String, Object?>{
                  'items': <Object?>[],
                  'total': 0,
                  'page': 1,
                  'pageSize': 20,
                },
              },
            ),
          );
        },
      ),
    );
    final session = SessionController(
      origin: Uri.parse('https://fixture.invalid'),
      store: _MemorySessionStore(),
      dio: dio,
    );
    await session.restore();
    return session;
  }

  Map<String, Object?> _userPayload() => <String, Object?>{
    'id': 'user-1',
    'email': 'owner@example.test',
    'displayName': displayName,
    'avatarAssetId': avatarAssetId,
    'createdAt': '2026-12-06T08:00:00Z',
  };
}

void main() {
  testWidgets(
    'SettingsScreen shows profile category with login email, fallback prefix, and sign-out action',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 950);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final server = _FixtureServer();
      final session = (await tester.runAsync(server.createSession))!;
      addTearDown(session.dispose);
      var signedOut = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsScreen(
              api: session.api,
              session: session,
              initialCategory: SettingsCategory.profile,
              onSignOut: () => signedOut = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('settings-nav-profile')),
        findsOneWidget,
      );
      expect(find.text('登录邮箱'), findsOneWidget);
      expect(find.text('owner@example.test'), findsOneWidget);
      expect(find.text('用户名'), findsOneWidget);

      final signOutButton = find.byKey(const ValueKey('profile-sign-out'));
      await tester.ensureVisible(signOutButton);
      await tester.tap(signOutButton);
      await tester.pumpAndSettle();
      expect(signedOut, isTrue);
    },
  );

  testWidgets(
    'updates and clears workspace display name via PATCH /api/v1/auth/me',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 950);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final server = _FixtureServer();
      final session = (await tester.runAsync(server.createSession))!;
      addTearDown(session.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ensureDaShadTheme(
                context,
                child: SingleChildScrollView(
                  child: ProfileSettingsSection(
                    api: session.api,
                    session: session,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final nicknameInput = find.byKey(
        const ValueKey('profile-nickname-input'),
      );
      final saveButton = find.byKey(const ValueKey('profile-nickname-save'));

      await tester.enterText(nicknameInput, 'Alice');
      await tester.pump();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(server.profilePatches.last, {'displayName': 'Alice'});
      expect(session.account?.effectiveDisplayName, 'Alice');
      expect(find.text('用户名已保存。'), findsOneWidget);

      await tester.enterText(nicknameInput, '');
      await tester.pump();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(server.profilePatches.last, {'displayName': null});
      expect(session.account?.displayName, isNull);
      expect(session.account?.effectiveDisplayName, 'owner');
      expect(find.text('已清除用户名，将默认显示邮箱前缀。'), findsOneWidget);
    },
  );

  testWidgets('uploads and removes avatar asset via profile settings', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 950);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final server = _FixtureServer();
    final session = (await tester.runAsync(server.createSession))!;
    addTearDown(session.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ensureDaShadTheme(
              context,
              child: SingleChildScrollView(
                child: ProfileSettingsSection(
                  api: session.api,
                  session: session,
                  pickAvatarFile: () async => (
                    name: 'avatar.png',
                    bytes: Uint8List.fromList(<int>[
                      0x89,
                      0x50,
                      0x4E,
                      0x47,
                      0x0D,
                      0x0A,
                      0x1A,
                      0x0A,
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('profile-avatar-upload')));
    await tester.pumpAndSettle();

    expect(server.profilePatches.last, {'avatarAssetId': 'avatar-asset-1'});
    expect(session.account?.avatarAssetId, 'avatar-asset-1');
    expect(find.text('头像已更新。'), findsOneWidget);

    final removeButton = find.byKey(const ValueKey('profile-avatar-remove'));
    expect(removeButton, findsOneWidget);
    await tester.tap(removeButton);
    await tester.pumpAndSettle();

    expect(server.profilePatches.last, {'avatarAssetId': null});
    expect(session.account?.avatarAssetId, isNull);
    expect(find.text('头像已移除。'), findsOneWidget);
  });

  testWidgets(
    'validates password form, handles invalid_credentials, and submits',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 950);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final server = _FixtureServer();
      final session = (await tester.runAsync(server.createSession))!;
      addTearDown(session.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ensureDaShadTheme(
                context,
                child: SingleChildScrollView(
                  child: ProfileSettingsSection(
                    api: session.api,
                    session: session,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final toggle = find.byKey(const ValueKey('profile-password-toggle'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      final currentField = find.byKey(
        const ValueKey('profile-current-password'),
      );
      final newField = find.byKey(const ValueKey('profile-new-password'));
      final confirmField = find.byKey(
        const ValueKey('profile-confirm-password'),
      );
      final submitButton = find.byKey(
        const ValueKey('profile-password-submit'),
      );

      await tester.enterText(currentField, 'old-secret-1234');
      await tester.enterText(newField, 'short');
      await tester.enterText(confirmField, 'short');
      await tester.ensureVisible(submitButton);
      await tester.tap(submitButton);
      await tester.pumpAndSettle();
      expect(find.text('新密码至少需要 12 个字符。'), findsOneWidget);
      expect(server.passwordPosts, isEmpty);

      await tester.enterText(newField, 'new-secret-123456');
      await tester.enterText(confirmField, 'mismatch-123456');
      await tester.tap(submitButton);
      await tester.pumpAndSettle();
      expect(find.text('两次输入的新密码不一致。'), findsOneWidget);

      server.rejectPassword = true;
      await tester.enterText(confirmField, 'new-secret-123456');
      await tester.tap(submitButton);
      await tester.pumpAndSettle();
      expect(find.text('当前密码不正确。'), findsOneWidget);
      expect(session.reauthenticationRequired, isFalse);

      server.rejectPassword = false;
      await tester.tap(submitButton);
      await tester.pumpAndSettle();
      expect(server.passwordPosts.last, {
        'currentPassword': 'old-secret-1234',
        'newPassword': 'new-secret-123456',
      });
      expect(find.text('密码已修改。当前设备保持登录，其他浏览器和已授权设备需重新登录。'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('profile-current-password')),
        findsNothing,
      );
    },
  );
}
