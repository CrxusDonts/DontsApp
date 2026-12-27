// Shares Flutter Material Scaffold with MaterialApp.router.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../data/session.dart';
import '../platform/window_chrome.dart';
import '../ui/core/ui_core.dart';
import 'responsive_layout.dart';
import 'workspace_shell.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.session,
    this.onSuccess,
    this.embedded = false,
  });

  final SessionController session;
  final VoidCallback? onSuccess;

  /// When `true`, renders cleanly inside a modal reauthentication dialog
  /// without the workspace canvas and titlebar drag chrome.
  final bool embedded;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  late final _email = TextEditingController(
    text: widget.session.account?.email,
  );
  final _emailFocus = FocusNode();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  late final DaSpringController _entrance = DaSpringController(
    vsync: this,
    value: widget.embedded ? 1.0 : 0.0,
    lowerBound: 0.0,
    upperBound: 1.0,
  );
  bool _entranceStarted = false;
  bool _showPassword = false;
  String? _validationError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = DaMotion.isReduced(context);
    if (reduced) {
      _entrance.jumpTo(1.0);
      _entranceStarted = true;
    } else if (!_entranceStarted && !widget.embedded) {
      _entranceStarted = true;
      _entrance.animateToSpring(1.0, spring: DaMotion.springFluid);
    }
  }

  bool _isComposing(TextEditingController controller) {
    final composing = controller.value.composing;
    return composing.isValid && !composing.isCollapsed;
  }

  bool get _anyComposing => _isComposing(_email) || _isComposing(_password);

  Future<void> _submit() async {
    if (widget.session.busy || _anyComposing) return;
    final emptyEmail = _email.text.trim().isEmpty;
    final emptyPass = _password.text.isEmpty;
    if (emptyEmail || emptyPass) {
      setState(() {
        _validationError = emptyEmail && emptyPass
            ? '请输入邮箱和密码'
            : emptyEmail
            ? '请输入邮箱'
            : '请输入密码';
      });
      if (emptyEmail) {
        _emailFocus.requestFocus();
      } else {
        _passwordFocus.requestFocus();
      }
      return;
    }
    if (_validationError != null) {
      setState(() => _validationError = null);
    }
    await widget.session.signIn(_email.text, _password.text);
    if (mounted &&
        widget.session.account != null &&
        !widget.session.reauthenticationRequired) {
      _password.clear();
      widget.onSuccess?.call();
    }
  }

  Widget _buildCardBody(
    BuildContext context,
    DaTokens da, {
    bool skeleton = false,
  }) {
    final session = widget.session;
    final busy = session.busy;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: da.accentSoft,
                borderRadius: da.borderRadiusTile,
              ),
              child: Icon(LucideIcons.bookOpen, size: 22, color: da.accentFg),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'DontsApp',
                    style: da.uiTextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      color: da.ink,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '你的个人工作区',
                    style: da.uiTextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      color: da.ink2,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: da.well,
            borderRadius: da.borderRadiusControl,
          ),
          child: Text(
            '连接 ${session.api.origin}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: da.monoTextStyle(
              fontSize: 11.5,
              height: 1.3,
              color: da.ink2,
            ),
          ),
        ),
        const SizedBox(height: 22),
        Text(
          '欢迎回来',
          style: da.uiTextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w600,
            height: 1.22,
            color: da.ink,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '继续阅读、写作，整理你的想法。',
          style: da.uiTextStyle(fontSize: 14, height: 1.5, color: da.ink2),
        ),
        const SizedBox(height: 22),
        if (skeleton) ...<Widget>[
          _FieldLabel(da: da, text: '邮箱'),
          const SizedBox(height: 6),
          Container(
            height: 40,
            decoration: BoxDecoration(
              color: da.well,
              borderRadius: da.borderRadiusControl,
            ),
          ),
          const SizedBox(height: 14),
          _FieldLabel(da: da, text: '密码'),
          const SizedBox(height: 6),
          Container(
            height: 40,
            decoration: BoxDecoration(
              color: da.well,
              borderRadius: da.borderRadiusControl,
            ),
          ),
          const SizedBox(height: 22),
          Container(
            height: 46,
            decoration: BoxDecoration(
              color: da.well,
              borderRadius: da.borderRadiusControl,
            ),
          ),
        ] else
          AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _FieldLabel(da: da, text: '邮箱'),
                const SizedBox(height: 6),
                ShadInput(
                  key: const ValueKey('login-email'),
                  constraints: const BoxConstraints(minHeight: 44),
                  focusNode: _emailFocus,
                  autofocus: true,
                  enabled: !busy,
                  controller: _email,
                  placeholder: const Text('输入邮箱'),
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const <String>[AutofillHints.email],
                  textInputAction: TextInputAction.next,
                  onChanged: (_) {
                    if (_validationError != null) {
                      setState(() => _validationError = null);
                    }
                  },
                  onSubmitted: (_) {
                    if (!_isComposing(_email)) {
                      _passwordFocus.requestFocus();
                    }
                  },
                ),
                const SizedBox(height: 14),
                _FieldLabel(da: da, text: '密码'),
                const SizedBox(height: 6),
                ShadInput(
                  key: const ValueKey('login-password'),
                  constraints: const BoxConstraints(minHeight: 44),
                  focusNode: _passwordFocus,
                  enabled: !busy,
                  controller: _password,
                  obscureText: !_showPassword,
                  placeholder: const Text('输入密码'),
                  autofillHints: const <String>[AutofillHints.password],
                  textInputAction: TextInputAction.done,
                  onChanged: (_) {
                    if (_validationError != null) {
                      setState(() => _validationError = null);
                    }
                  },
                  trailing: WorkspaceIconButton(
                    tooltip: _showPassword ? '隐藏密码' : '显示密码',
                    icon: _showPassword ? LucideIcons.eyeOff : LucideIcons.eye,
                    size: 26,
                    iconSize: 15,
                    onPressed: busy
                        ? null
                        : () => setState(() => _showPassword = !_showPassword),
                  ),
                  onSubmitted: (_) => _submit(),
                ),
                if ((_validationError ?? session.error)
                    case final error?) ...<Widget>[
                  const SizedBox(height: 14),
                  Semantics(
                    liveRegion: true,
                    child: Container(
                      key: const ValueKey('login-error'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: da.dangerTint,
                        borderRadius: da.borderRadiusTile,
                        border: Border.all(
                          color: da.danger.withValues(alpha: 0.25),
                          width: 0.5,
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: Icon(
                              LucideIcons.circleAlert,
                              size: 15,
                              color: da.danger,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              error,
                              style: da.uiTextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: da.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                ShadButton(
                  key: const ValueKey('login-submit'),
                  width: double.infinity,
                  height: 48,
                  enabled: !busy,
                  onPressed: busy ? null : _submit,
                  child: DaBusyLabel(
                    busy: busy,
                    label: '登录',
                    busyLabel: '正在登录',
                    style: da.uiTextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: da.onAction,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final da = context.da;
        final restoring = session.restoring;
        final compact = isCompactViewport(context);

        if (widget.embedded) {
          return ColoredBox(
            color: da.readingSurfaceSolid,
            child: SingleChildScrollView(
              padding: EdgeInsets.all(compact ? 20 : 28),
              child: restoring
                  ? DaSkeleton(
                      key: const ValueKey('login-restoring-skeleton'),
                      enabled: true,
                      child: _buildCardBody(context, da, skeleton: true),
                    )
                  : _buildCardBody(context, da),
            ),
          );
        }

        final card = AnimatedBuilder(
          animation: _entrance,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 384),
            child: DaGlassPanel(
              material: DaGlassMaterial.glass,
              radius: da.radiusHeroPanel,
              padding: EdgeInsets.all(compact ? 24 : 30),
              child: restoring
                  ? DaSkeleton(
                      key: const ValueKey('login-restoring-skeleton'),
                      enabled: true,
                      child: _buildCardBody(context, da, skeleton: true),
                    )
                  : _buildCardBody(context, da),
            ),
          ),
          builder: (context, child) {
            final t = _entrance.value.clamp(0.0, 1.0);
            if (t >= 0.999) return child!;
            return Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, 8.0 * (1.0 - t)),
                child: child,
              ),
            );
          },
        );

        return DaAtmosphereScaffold(
          variant: DaAtmosphereVariant.scenic,
          body: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 20 : 32,
                      vertical: 24,
                    ),
                    child: card,
                  ),
                ),
              ),
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: kMacTitlebarHeight,
                child: WindowDragArea(child: SizedBox.expand()),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _entrance.dispose();
    _email.dispose();
    _emailFocus.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.da, required this.text});

  final DaTokens da;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        style: da.uiTextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          height: 1.3,
          color: da.ink2,
        ),
      ),
    );
  }
}
