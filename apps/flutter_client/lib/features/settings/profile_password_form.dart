import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/workspace_shell.dart';
import '../../data/api_client.dart';
import '../../data/session.dart';
import '../../ui/core/ui_core.dart';
import 'settings_ui_helpers.dart';

class ProfilePasswordForm extends StatefulWidget {
  const ProfilePasswordForm({
    super.key,
    required this.api,
    this.session,
    required this.busy,
    required this.onBusyChanged,
    required this.onFeedback,
    required this.onCancel,
    required this.onChanged,
  });

  final ApiClient api;
  final SessionController? session;
  final bool busy;
  final ValueChanged<bool> onBusyChanged;
  final void Function(DaStatusTone tone, String message) onFeedback;
  final VoidCallback onCancel;
  final VoidCallback onChanged;

  @override
  State<ProfilePasswordForm> createState() => _ProfilePasswordFormState();
}

class _ProfilePasswordFormState extends State<ProfilePasswordForm> {
  final _currentPassword = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmPassword = TextEditingController();
  bool _showCurrent = false;
  bool _showNew = false;
  bool _showConfirm = false;

  @override
  void dispose() {
    _currentPassword.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  bool _isComposing(TextEditingController controller) {
    final composing = controller.value.composing;
    return composing.isValid && !composing.isCollapsed;
  }

  Future<void> _submit() async {
    if (widget.busy ||
        _isComposing(_currentPassword) ||
        _isComposing(_newPassword) ||
        _isComposing(_confirmPassword)) {
      return;
    }
    final current = _currentPassword.text;
    final next = _newPassword.text;
    final confirm = _confirmPassword.text;
    String? error;
    if (current.isEmpty) {
      error = '请输入当前密码。';
    } else if (next.length < 12) {
      error = '新密码至少需要 12 个字符。';
    } else if (utf8.encode(next).length > 72) {
      error = '新密码 UTF-8 编码不能超过 72 字节。';
    } else if (next == current) {
      error = '新密码不能与当前密码相同。';
    } else if (confirm != next) {
      error = '两次输入的新密码不一致。';
    }
    if (error != null) {
      widget.onFeedback(DaStatusTone.danger, error);
      return;
    }
    widget.onBusyChanged(true);
    try {
      if (widget.session case final session?) {
        await session.changePassword(
          currentPassword: current,
          newPassword: next,
        );
      } else {
        await widget.api.post(
          '/api/v1/auth/password',
          data: {'currentPassword': current, 'newPassword': next},
        );
      }
      if (!mounted) return;
      _currentPassword.clear();
      _newPassword.clear();
      _confirmPassword.clear();
      widget.onFeedback(
        DaStatusTone.success,
        '密码已修改。当前设备保持登录，其他浏览器和已授权设备需重新登录。',
      );
    } on ApiException catch (failure) {
      if (!mounted) return;
      final message =
          failure.statusCode == 401 && failure.code == 'invalid_credentials'
          ? '当前密码不正确。'
          : failure.statusCode == 429
          ? '尝试过于频繁，请 1 分钟后再试。'
          : failure.message;
      widget.onFeedback(DaStatusTone.danger, message);
    } on Exception {
      if (!mounted) return;
      widget.onFeedback(DaStatusTone.danger, '修改密码失败，请重试。');
    } finally {
      if (mounted) widget.onBusyChanged(false);
    }
  }

  Widget _passwordField({
    required Key fieldKey,
    required String label,
    required TextEditingController controller,
    required bool visible,
    required VoidCallback onToggleVisible,
    required String toggleLabel,
    required List<String> autofillHints,
    required TextInputAction action,
    ValueChanged<String>? onSubmitted,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      SettingsFieldLabel(label),
      ShadInput(
        key: fieldKey,
        controller: controller,
        enabled: !widget.busy,
        obscureText: !visible,
        autofillHints: autofillHints,
        textInputAction: action,
        onChanged: (_) => widget.onChanged(),
        onSubmitted: onSubmitted,
        trailing: WorkspaceIconButton(
          tooltip: visible ? '隐藏$toggleLabel' : '显示$toggleLabel',
          icon: visible ? LucideIcons.eyeOff : LucideIcons.eye,
          size: 26,
          iconSize: 15,
          onPressed: widget.busy ? null : onToggleVisible,
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: da.well.withValues(alpha: 0.45),
        borderRadius: da.borderRadiusTile,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _passwordField(
            fieldKey: const ValueKey('profile-current-password'),
            label: '当前密码',
            controller: _currentPassword,
            visible: _showCurrent,
            onToggleVisible: () => setState(() => _showCurrent = !_showCurrent),
            toggleLabel: '当前密码',
            autofillHints: const <String>[AutofillHints.password],
            action: TextInputAction.next,
          ),
          const SizedBox(height: 12),
          _passwordField(
            fieldKey: const ValueKey('profile-new-password'),
            label: '新密码',
            controller: _newPassword,
            visible: _showNew,
            onToggleVisible: () => setState(() => _showNew = !_showNew),
            toggleLabel: '新密码',
            autofillHints: const <String>[AutofillHints.newPassword],
            action: TextInputAction.next,
          ),
          const SizedBox(height: 12),
          _passwordField(
            fieldKey: const ValueKey('profile-confirm-password'),
            label: '确认新密码',
            controller: _confirmPassword,
            visible: _showConfirm,
            onToggleVisible: () => setState(() => _showConfirm = !_showConfirm),
            toggleLabel: '确认密码',
            autofillHints: const <String>[AutofillHints.newPassword],
            action: TextInputAction.done,
            onSubmitted: (_) => unawaited(_submit()),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              ShadButton.ghost(
                size: ShadButtonSize.sm,
                enabled: !widget.busy,
                onPressed: widget.busy
                    ? null
                    : () {
                        _currentPassword.clear();
                        _newPassword.clear();
                        _confirmPassword.clear();
                        widget.onCancel();
                      },
                child: const Text('取消'),
              ),
              const SizedBox(width: 8),
              ShadButton.outline(
                key: const ValueKey('profile-password-submit'),
                size: ShadButtonSize.sm,
                enabled: !widget.busy,
                onPressed: widget.busy ? null : _submit,
                child: DaBusyLabel(
                  busy: widget.busy,
                  label: '确认修改密码',
                  busyLabel: '正在修改密码',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
