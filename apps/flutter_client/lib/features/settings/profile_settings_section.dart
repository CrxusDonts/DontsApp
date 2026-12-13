import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:mime/mime.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/workspace_account_avatar.dart';
import '../../data/api_client.dart';
import '../../data/asset_service.dart';
import '../../data/session.dart';
import '../../ui/core/ui_core.dart';
import '../agent/agent_workspace_cache.dart';
import 'profile_password_form.dart';
import 'settings_ui_helpers.dart';

class ProfileSettingsSection extends StatefulWidget {
  const ProfileSettingsSection({
    super.key,
    required this.api,
    this.session,
    this.onOpenDevices,
    this.onSignOut,
    this.pickAvatarFile,
  });

  final ApiClient api;
  final SessionController? session;
  final VoidCallback? onOpenDevices;
  final VoidCallback? onSignOut;
  final Future<({String name, Uint8List bytes})?> Function()? pickAvatarFile;

  @override
  State<ProfileSettingsSection> createState() => _ProfileSettingsSectionState();
}

class _ProfileSettingsSectionState extends State<ProfileSettingsSection> {
  static const _allowedMimeTypes = <String>{
    'image/png',
    'image/jpeg',
    'image/webp',
    'image/gif',
    'image/avif',
  };

  final _nickname = TextEditingController();

  Account? _fetchedAccount;
  String? _lastSyncedId;
  String? _lastSyncedDisplayName;
  bool _loading = false;
  String? _loadError;

  bool _avatarBusy = false;
  bool _nicknameBusy = false;
  String? _profileMessage;
  KbStatusTone _profileTone = KbStatusTone.success;

  bool _passwordExpanded = false;
  bool _passwordBusy = false;
  String? _passwordMessage;
  KbStatusTone _passwordTone = KbStatusTone.success;

  Account? get _account => widget.session?.account ?? _fetchedAccount;

  @override
  void initState() {
    super.initState();
    widget.session?.addListener(_syncFromSession);
    if (widget.session?.account != null) {
      _syncNicknameFrom(_account);
    } else {
      unawaited(_loadProfile());
    }
  }

  @override
  void didUpdateWidget(ProfileSettingsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      oldWidget.session?.removeListener(_syncFromSession);
      widget.session?.addListener(_syncFromSession);
    }
    if (oldWidget.api != widget.api || oldWidget.session != widget.session) {
      if (widget.session?.account != null) {
        _syncNicknameFrom(_account);
      } else {
        unawaited(_loadProfile());
      }
    }
  }

  @override
  void dispose() {
    widget.session?.removeListener(_syncFromSession);
    _nickname.dispose();
    super.dispose();
  }

  void _syncFromSession() {
    if (!mounted) return;
    setState(() => _syncNicknameFrom(_account));
  }

  void _syncNicknameFrom(Account? account) {
    if (account == null) return;
    final nextName = account.displayName ?? '';
    if (_lastSyncedId != account.id || _lastSyncedDisplayName != nextName) {
      _lastSyncedId = account.id;
      _lastSyncedDisplayName = nextName;
      _nickname.text = nextName;
    }
  }

  bool _isComposing(TextEditingController controller) {
    final composing = controller.value.composing;
    return composing.isValid && !composing.isCollapsed;
  }

  Future<void> _loadProfile() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final loaded = Account.fromJson(await widget.api.get('/api/v1/auth/me'));
      if (!mounted) return;
      setState(() {
        _fetchedAccount = loaded;
        _loading = false;
        _syncNicknameFrom(loaded);
      });
    } on ApiException catch (failure) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = failure.message;
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = '无法读取个人资料，请重试。';
      });
    }
  }

  Future<Account> _patchProfile({
    bool setDisplayName = false,
    String? displayName,
    bool setAvatarAssetId = false,
    String? avatarAssetId,
  }) async {
    if (widget.session case final session?) {
      return session.updateProfile(
        setDisplayName: setDisplayName,
        displayName: displayName,
        setAvatarAssetId: setAvatarAssetId,
        avatarAssetId: avatarAssetId,
      );
    }
    final payload = <String, Object?>{
      if (setDisplayName) 'displayName': displayName,
      if (setAvatarAssetId) 'avatarAssetId': avatarAssetId,
    };
    final updated = Account.fromJson(
      await widget.api.patch('/api/v1/auth/me', data: payload),
    );
    _fetchedAccount = updated;
    return updated;
  }

  Future<({String name, Uint8List bytes})?> _pickImage() async {
    if (widget.pickAvatarFile case final customPicker?) {
      return customPicker();
    }
    final file = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(
          label: '头像图片',
          extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif', 'avif'],
          mimeTypes: [
            'image/png',
            'image/jpeg',
            'image/webp',
            'image/gif',
            'image/avif',
          ],
        ),
      ],
    );
    if (file == null) return null;
    return (name: file.name, bytes: await file.readAsBytes());
  }

  String _mapAvatarError(Object error) {
    if (error is ApiException) {
      if (error.statusCode == 503) {
        return '附件服务未启用或暂不可用，当前无法上传头像。';
      }
      if (error.statusCode == 404) {
        return '头像资源不存在或不可访问，请重新上传。';
      }
      return error.message;
    }
    return '更新头像失败，请重试。';
  }

  Future<void> _uploadAvatar() async {
    if (_account == null || _avatarBusy) return;
    final picked = await _pickImage();
    if (!mounted || picked == null) return;
    final bytes = picked.bytes;
    final mime = lookupMimeType(picked.name, headerBytes: bytes);
    if (!_allowedMimeTypes.contains(mime)) {
      setState(() {
        _profileTone = KbStatusTone.danger;
        _profileMessage = '请选择 PNG、JPG、WebP、GIF 或 AVIF 格式的图片。';
      });
      return;
    }
    if (bytes.isEmpty || bytes.length > AssetService.maxUploadBytes) {
      setState(() {
        _profileTone = KbStatusTone.danger;
        _profileMessage = '请选择不超过 6 MiB 的非空图片。';
      });
      return;
    }
    setState(() {
      _avatarBusy = true;
      _profileMessage = null;
    });
    try {
      final asset = await AssetService(widget.api).upload(
        filename: picked.name,
        mimeType: mime!,
        bytes: bytes,
        kind: 'image',
      );
      final assetId = asset['id'] as String;
      AgentAssetMemoryCache.forApi(widget.api).put(assetId, bytes);
      final updated = await _patchProfile(
        setAvatarAssetId: true,
        avatarAssetId: assetId,
      );
      if (!mounted) return;
      setState(() {
        _syncNicknameFrom(updated);
        _profileTone = KbStatusTone.success;
        _profileMessage = '头像已更新。';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _profileTone = KbStatusTone.danger;
        _profileMessage = _mapAvatarError(error);
      });
    } finally {
      if (mounted) setState(() => _avatarBusy = false);
    }
  }

  Future<void> _removeAvatar() async {
    final current = _account;
    if (current == null || current.avatarAssetId == null || _avatarBusy) return;
    setState(() {
      _avatarBusy = true;
      _profileMessage = null;
    });
    try {
      final updated = await _patchProfile(
        setAvatarAssetId: true,
        avatarAssetId: null,
      );
      if (!mounted) return;
      setState(() {
        _syncNicknameFrom(updated);
        _profileTone = KbStatusTone.success;
        _profileMessage = '头像已移除。';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _profileTone = KbStatusTone.danger;
        _profileMessage = _mapAvatarError(error);
      });
    } finally {
      if (mounted) setState(() => _avatarBusy = false);
    }
  }

  Future<void> _saveNickname() async {
    if (_account == null || _nicknameBusy || _isComposing(_nickname)) return;
    final trimmed = _nickname.text.trim();
    if (trimmed.runes.length > 50) {
      setState(() {
        _profileTone = KbStatusTone.danger;
        _profileMessage = '用户名长度不能超过 50 个字符。';
      });
      return;
    }
    setState(() {
      _nicknameBusy = true;
      _profileMessage = null;
    });
    try {
      final updated = await _patchProfile(
        setDisplayName: true,
        displayName: trimmed.isEmpty ? null : trimmed,
      );
      if (!mounted) return;
      setState(() {
        _lastSyncedId = updated.id;
        _lastSyncedDisplayName = updated.displayName ?? '';
        _nickname.text = updated.displayName ?? '';
        _profileTone = KbStatusTone.success;
        _profileMessage = trimmed.isEmpty ? '已清除用户名，将默认显示邮箱前缀。' : '用户名已保存。';
      });
    } on ApiException catch (failure) {
      if (!mounted) return;
      setState(() {
        _profileTone = KbStatusTone.danger;
        _profileMessage = failure.message;
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _profileTone = KbStatusTone.danger;
        _profileMessage = '保存用户名失败，请重试。';
      });
    } finally {
      if (mounted) setState(() => _nicknameBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final kb = context.kb;
    final account = _account;
    final effectiveName = account?.effectiveDisplayName ?? 'D';
    final emailPrefix = account?.emailLocalPart ?? '';
    final nicknameDirty =
        _nickname.text.trim() != (account?.displayName ?? '').trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SettingsSectionHeader(
          title: '个人资料',
          description: '管理工作区头像、用户名与账号安全设置。',
        ),
        if (_loading && account == null)
          const Padding(
            padding: EdgeInsets.only(bottom: 14),
            child: KbLoadingStatus('正在读取个人资料…'),
          ),
        if (_loadError case final error?)
          SettingsNoticeBanner(
            message: error,
            action: ShadButton.outline(
              size: ShadButtonSize.sm,
              onPressed: _loadProfile,
              child: const Text('重试'),
            ),
          ),
        if (_profileMessage case final message?)
          SettingsNoticeBanner(message: message, tone: _profileTone),
        SettingsGroup(
          title: '个人资料',
          children: <Widget>[
            SettingsRow(
              title: '头像',
              description: '支持 PNG、JPG、WebP、GIF、AVIF，单张不超过 6 MiB。与公开博客站长头像独立。',
              expandedChild: Row(
                children: <Widget>[
                  WorkspaceAccountAvatar(
                    api: widget.api,
                    displayName: effectiveName,
                    avatarAssetId: account?.avatarAssetId,
                    size: 56,
                    fontSize: 22,
                    borderColor: kb.hairline,
                    borderWidth: 0.5,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        ShadButton.outline(
                          key: const ValueKey('profile-avatar-upload'),
                          size: ShadButtonSize.sm,
                          enabled: account != null && !_avatarBusy,
                          onPressed: account == null || _avatarBusy
                              ? null
                              : _uploadAvatar,
                          child: KbBusyLabel(
                            busy: _avatarBusy,
                            label: account?.avatarAssetId != null
                                ? '更换头像'
                                : '上传头像',
                            busyLabel: '正在处理头像',
                          ),
                        ),
                        if (account?.avatarAssetId != null)
                          ShadButton.ghost(
                            key: const ValueKey('profile-avatar-remove'),
                            size: ShadButtonSize.sm,
                            enabled: !_avatarBusy,
                            onPressed: _avatarBusy ? null : _removeAvatar,
                            child: const Text('移除头像'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SettingsRow(
              title: '用户名',
              description: '显示在侧栏账户区和首页问候语中；留空时默认显示邮箱前缀。',
              expandedChild: Row(
                children: <Widget>[
                  Expanded(
                    child: ShadInput(
                      key: const ValueKey('profile-nickname-input'),
                      controller: _nickname,
                      enabled: account != null && !_nicknameBusy,
                      placeholder: Text(
                        emailPrefix.isNotEmpty ? emailPrefix : '输入用户名',
                      ),
                      textInputAction: TextInputAction.done,
                      onChanged: (_) => setState(() {
                        _profileMessage = null;
                      }),
                      onSubmitted: (_) => unawaited(_saveNickname()),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ShadButton(
                    key: const ValueKey('profile-nickname-save'),
                    size: ShadButtonSize.sm,
                    enabled: account != null && !_nicknameBusy && nicknameDirty,
                    onPressed:
                        account == null || _nicknameBusy || !nicknameDirty
                        ? null
                        : _saveNickname,
                    child: KbBusyLabel(
                      busy: _nicknameBusy,
                      label: '保存',
                      busyLabel: '正在保存',
                      style: kb.uiTextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: kb.onGlow,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_passwordMessage case final message?)
          SettingsNoticeBanner(message: message, tone: _passwordTone),
        SettingsGroup(
          title: '账号与安全',
          children: <Widget>[
            SettingsRow(
              title: '登录邮箱',
              description: '仅用于登录认证，不可修改。',
              trailing: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: kb.well,
                  borderRadius: kb.borderRadiusFull,
                ),
                child: Text(
                  account?.email ?? '—',
                  style: kb.monoTextStyle(fontSize: 12.5, color: kb.ink2),
                ),
              ),
            ),
            SettingsRow(
              title: '创建时间',
              trailing: Text(
                account?.createdAt != null
                    ? kbFormatChineseDateTime(account!.createdAt)
                    : '—',
                style: kb.tabularTextStyle(fontSize: 13, color: kb.ink2),
              ),
            ),
            SettingsRow(
              title: '修改密码',
              description: '至少 12 位且 UTF-8 编码不超过 72 字节；修改成功后其他浏览器和已授权设备需重新登录。',
              trailing: ShadButton.outline(
                key: const ValueKey('profile-password-toggle'),
                size: ShadButtonSize.sm,
                enabled: account != null && !_passwordBusy,
                onPressed: account == null || _passwordBusy
                    ? null
                    : () => setState(() {
                        _passwordExpanded = !_passwordExpanded;
                        _passwordMessage = null;
                      }),
                child: Text(_passwordExpanded ? '收起' : '修改密码'),
              ),
              expandedChild: _passwordExpanded
                  ? ProfilePasswordForm(
                      api: widget.api,
                      session: widget.session,
                      busy: _passwordBusy,
                      onBusyChanged: (busy) =>
                          setState(() => _passwordBusy = busy),
                      onChanged: () {
                        if (_passwordMessage != null) {
                          setState(() => _passwordMessage = null);
                        }
                      },
                      onFeedback: (tone, message) => setState(() {
                        _passwordTone = tone;
                        _passwordMessage = message;
                        if (tone == KbStatusTone.success) {
                          _passwordExpanded = false;
                        }
                      }),
                      onCancel: () => setState(() {
                        _passwordExpanded = false;
                        _passwordMessage = null;
                      }),
                    )
                  : null,
            ),
            if (widget.onOpenDevices case final openDevices?)
              SettingsRow(
                title: '设备与会话',
                description: '查看并撤销已授权的 CLI 与浏览器扩展会话。',
                trailing: Icon(
                  LucideIcons.chevronRight,
                  size: 16,
                  color: kb.ink3,
                ),
                onTap: openDevices,
              ),
            if (widget.onSignOut case final signOut?)
              SettingsRow(
                title: '退出登录',
                description: '仅退出当前设备会话，不影响其他已登录设备。',
                trailing: ShadButton.destructive(
                  key: const ValueKey('profile-sign-out'),
                  size: ShadButtonSize.sm,
                  onPressed: signOut,
                  child: const Text('退出登录'),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
