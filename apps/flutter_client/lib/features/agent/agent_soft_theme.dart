// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../app/workspace_theme.dart';
import '../../ui/core/kb_tokens.dart';

/// 沿用工作区的明暗主题。只调整 Agent 内卡片层级和代码排版。
class AgentSoftTheme extends StatelessWidget {
  const AgentSoftTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final parent = Theme.of(context);
    final kb = context.kb;
    const mono = 'Agent JetBrains Mono';
    if (kb.fontMono == mono) return ensureKbShadTheme(context, child: child);
    final local = kb.copyWith(
      radiusPanel: 20,
      radiusTile: 14,
      radiusRibbon: 10,
      fontMono: mono,
      fontMonoFallback: [...kb.fontMonoFallback, ...kb.fontUiFallback],
    );
    return Theme(
      data: parent.copyWith(
        extensions: [
          for (final extension in parent.extensions.values)
            if (extension is! KbTokens) extension,
          local,
        ],
      ),
      child: ensureKbShadTheme(context, child: child),
    );
  }
}

extension AgentSoftTokens on KbTokens {
  /// 浮层可能覆盖 WebView，使用不透明阅读底色。
  BoxDecoration agentPanel({bool floating = false}) => BoxDecoration(
    color: floating ? readingSurfaceSolid : glass,
    borderRadius: borderRadiusPanel,
    border: Border.all(color: rimFlat, width: .5),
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
    final kb = context.kb;
    return Container(
      padding: padding,
      width: width,
      constraints: constraints,
      clipBehavior: Clip.antiAlias,
      decoration: fullScreen
          ? BoxDecoration(color: kb.readingSurfaceSolid)
          : kb
                .agentPanel(floating: floating)
                .copyWith(borderRadius: borderRadius),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

class AgentSoftIconButton extends StatelessWidget {
  const AgentSoftIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.size = 32,
    this.iconSize = 16,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final kb = context.kb;
    return SizedBox.square(
      dimension: size,
      child: IconButton(
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          foregroundColor: kb.ink2,
          hoverColor: kb.well,
          disabledForegroundColor: kb.ink3,
          focusColor: kb.well,
        ),
        icon: Icon(icon, size: iconSize),
      ),
    );
  }
}
