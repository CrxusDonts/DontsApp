// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../app/workspace_theme.dart';
import '../../ui/core/da_icon_button.dart';
import '../../ui/core/da_tokens.dart';

/// 沿用工作区的明暗主题。只为代码和终端补充等宽字体。
class AgentSoftTheme extends StatelessWidget {
  const AgentSoftTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final parent = Theme.of(context);
    final da = context.da;
    const mono = 'Agent JetBrains Mono';
    if (da.fontMono == mono) return ensureDaShadTheme(context, child: child);
    final local = da.copyWith(
      fontMono: mono,
      fontMonoFallback: [...da.fontMonoFallback, ...da.fontUiFallback],
    );
    return Theme(
      data: parent.copyWith(
        extensions: [
          for (final extension in parent.extensions.values)
            if (extension is! DaTokens) extension,
          local,
        ],
      ),
      child: ensureDaShadTheme(context, child: child),
    );
  }
}

extension AgentSoftTokens on DaTokens {
  /// 浮层可能覆盖 WebView，使用不透明阅读底色。
  BoxDecoration agentPanel({bool floating = false}) => BoxDecoration(
    color: floating ? glassChrome : surface,
    borderRadius: borderRadiusPanel,
    border: Border.all(color: hairline),
    boxShadow: floating ? shadowOverlay : shadowGlass,
  );
}

class AgentSoftPanel extends StatelessWidget {
  const AgentSoftPanel({
    super.key,
    required this.child,
    this.padding,
    this.width,
    this.constraints,
    this.borderRadius,
    this.floating = false,
    this.fullScreen = false,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final BoxConstraints? constraints;
  final BorderRadius? borderRadius;
  final bool floating;
  final bool fullScreen;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Container(
      padding: padding,
      width: width,
      constraints: constraints,
      clipBehavior: Clip.antiAlias,
      decoration: fullScreen
          ? BoxDecoration(color: da.readingSurfaceSolid)
          : da
                .agentPanel(floating: floating)
                .copyWith(borderRadius: borderRadius),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

class AgentSoftIconButton extends DaIconButton {
  const AgentSoftIconButton({
    super.key,
    required super.tooltip,
    required super.icon,
    required super.onPressed,
    super.size,
    super.iconSize,
  });
}
