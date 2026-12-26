import 'dart:async';

// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';

class AgentThreadGoalBubble extends StatefulWidget {
  const AgentThreadGoalBubble({
    super.key,
    required this.menu,
    required this.text,
    required this.compact,
    required this.maxBubbleWidth,
    required this.allowCopy,
    required this.authoredByUser,
    this.onEdit,
    this.isEditing = false,
  });

  final Widget? menu;
  final String text;
  final bool compact;
  final double maxBubbleWidth;
  final bool allowCopy, authoredByUser;
  final VoidCallback? onEdit;
  final bool isEditing;

  @override
  State<AgentThreadGoalBubble> createState() => _AgentThreadGoalBubbleState();
}

class _AgentThreadGoalBubbleState extends State<AgentThreadGoalBubble> {
  bool _hovered = false;
  bool _focused = false;
  bool _copied = false;
  Timer? _copiedResetTimer;

  @override
  void dispose() {
    _copiedResetTimer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.text));
      if (!mounted) return;
      _copiedResetTimer?.cancel();
      setState(() => _copied = true);
      _copiedResetTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _copied = false);
      });
    } on PlatformException {
      // Clipboard errors stay silent inside passive user bubbles.
    }
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final touch = switch (Theme.of(context).platform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    };
    final showCopy =
        widget.allowCopy &&
        (_hovered ||
            _copied ||
            _focused ||
            touch ||
            MediaQuery.accessibleNavigationOf(context));
    final bubble = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: widget.maxBubbleWidth),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        decoration: BoxDecoration(
          color: widget.authoredByUser ? da.well : da.surface,
          borderRadius: da.borderRadiusPanel,
          border: widget.authoredByUser
              ? null
              : Border.all(color: da.rimFlat, width: 0.5),
        ),
        child: Text(
          widget.text,
          style: da.uiTextStyle(fontSize: 14, height: 1.62, color: da.ink),
        ),
      ),
    );

    if (!widget.allowCopy && widget.onEdit == null && widget.menu == null) {
      return bubble;
    }

    return Focus(
      canRequestFocus: false,
      onFocusChange: (value) => setState(() => _focused = value),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            ?widget.menu,
            if (widget.onEdit case final onEdit?)
              Tooltip(
                message: '编辑',
                child: InkWell(
                  key: const ValueKey('agent-edit-latest-message'),
                  borderRadius: da.borderRadiusControl,
                  onTap: onEdit,
                  child: Padding(
                    padding: EdgeInsets.all(touch ? 12 : 6),
                    child: Icon(
                      LucideIcons.pencil,
                      size: 13.5,
                      color: widget.isEditing ? da.accentFg : da.ink2,
                    ),
                  ),
                ),
              ),
            if (widget.allowCopy)
              AnimatedOpacity(
                opacity: showCopy ? 1 : 0,
                duration: DaMotion.fadeFastOf(context),
                child: IgnorePointer(
                  ignoring: !showCopy,
                  child: Tooltip(
                    message: _copied ? '已复制' : '复制内容',
                    child: InkWell(
                      borderRadius: da.borderRadiusControl,
                      onTap: _copy,
                      child: Padding(
                        padding: EdgeInsets.all(touch ? 12 : 6),
                        child: Icon(
                          _copied ? LucideIcons.check : LucideIcons.copy,
                          size: 13.5,
                          color: _copied ? da.success : da.fgFaint,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 4),
            Flexible(child: bubble),
          ],
        ),
      ),
    );
  }
}

class AgentThreadSourceRefBadgePill extends StatefulWidget {
  const AgentThreadSourceRefBadgePill({
    super.key,
    required this.title,
    this.versionLabel,
    required this.active,
    this.onTap,
  });

  final String title;
  final String? versionLabel;
  final bool active;
  final VoidCallback? onTap;

  @override
  State<AgentThreadSourceRefBadgePill> createState() =>
      _AgentThreadSourceRefBadgePillState();
}

class _AgentThreadSourceRefBadgePillState
    extends State<AgentThreadSourceRefBadgePill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final version = widget.versionLabel?.trim() ?? '';
    final prefix = widget.active ? '正在修改' : '基于';
    final label = '$prefix《${widget.title}》$version';
    final interactive = widget.onTap != null;

    final pill = DaAnimatedSurface(
      duration: DaMotion.fadeFastOf(context),
      curve: DaMotion.tactileCurve,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
      decoration: BoxDecoration(
        color: widget.active
            ? (_hovered && interactive
                  ? da.accentSoft
                  : da.accentSoft.withValues(alpha: 0.85))
            : (_hovered && interactive
                  ? da.subtle
                  : da.subtle.withValues(alpha: 0.78)),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            LucideIcons.gitBranch,
            size: 12,
            color: widget.active ? da.accent : da.fgMuted,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: da.uiTextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: widget.active ? da.accentFg : da.fg,
              ),
            ),
          ),
          if (interactive) ...<Widget>[
            const SizedBox(width: 4),
            Icon(
              LucideIcons.arrowUpRight,
              size: 11.5,
              color: widget.active ? da.accentFg : da.fgMuted,
            ),
          ],
        ],
      ),
    );

    if (!interactive) return pill;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: widget.onTap,
          child: pill,
        ),
      ),
    );
  }
}

class AgentThreadWorkRefPill extends StatefulWidget {
  const AgentThreadWorkRefPill({
    super.key,
    required this.ref,
    required this.title,
    this.prefix,
    this.versionLabel,
    this.onTap,
  });

  final Map<String, dynamic> ref;
  final String title;
  final String? prefix;
  final String? versionLabel;
  final VoidCallback? onTap;

  @override
  State<AgentThreadWorkRefPill> createState() => _AgentThreadWorkRefPillState();
}

class _AgentThreadWorkRefPillState extends State<AgentThreadWorkRefPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final type = widget.ref['refType'];
    final icon = switch (type) {
      'output' => LucideIcons.fileOutput,
      'document' => LucideIcons.fileText,
      'material' => LucideIcons.bookOpen,
      'proposal' => LucideIcons.fileDiff,
      'capture' => LucideIcons.inbox,
      _ => LucideIcons.link2,
    };
    final version = widget.versionLabel?.trim() ?? '';
    final label = '${widget.prefix ?? ''}《${widget.title}》$version';
    final interactive = widget.onTap != null;
    final bg = _hovered ? da.well : da.surface;
    final fg = da.ink;
    final chipRadius = da.borderRadiusRibbon;

    final chip = Container(
      constraints: const BoxConstraints(maxWidth: 280),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: chipRadius,
        border: Border.all(color: da.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 13, color: da.ink2),
          const SizedBox(width: 7),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.prefix != null || version.isNotEmpty)
                  Text(
                    [
                      ?widget.prefix,
                      if (version.isNotEmpty) version,
                    ].join(' · '),
                    style: da.tabularTextStyle(fontSize: 11, color: da.ink2),
                  ),
                Text(
                  widget.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: da.uiTextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (!interactive) return chip;
    return Semantics(
      container: true,
      button: true,
      label: label,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Material(
          color: Colors.transparent,
          borderRadius: chipRadius,
          child: InkWell(
            borderRadius: chipRadius,
            onTap: widget.onTap,
            child: chip,
          ),
        ),
      ),
    );
  }
}

class AgentThreadJumpToLatestSwitcher extends StatelessWidget {
  const AgentThreadJumpToLatestSwitcher({
    super.key,
    required this.visible,
    required this.onPressed,
  });

  final bool visible;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return DaInactive(
      inactive: !visible,
      child: AnimatedSwitcher(
        duration: DaMotion.resolve(context, DaMotion.snappyDuration),
        reverseDuration: DaMotion.fadeFastOf(context),
        switchInCurve: DaMotion.snappyCurve,
        switchOutCurve: DaMotion.tactileCurve,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: animation.drive(
              Tween<Offset>(begin: const Offset(0, 0.25), end: Offset.zero),
            ),
            child: ScaleTransition(
              scale: animation.drive(Tween<double>(begin: 0.92, end: 1.0)),
              child: child,
            ),
          ),
        ),
        child: visible
            ? AgentThreadJumpToLatestPill(onPressed: onPressed)
            : const SizedBox.shrink(),
      ),
    );
  }
}

class AgentThreadJumpToLatestPill extends StatefulWidget {
  const AgentThreadJumpToLatestPill({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  State<AgentThreadJumpToLatestPill> createState() =>
      _AgentThreadJumpToLatestPillState();
}

class _AgentThreadJumpToLatestPillState
    extends State<AgentThreadJumpToLatestPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: widget.onPressed,
          child: Container(
            key: const ValueKey('agent-jump-to-latest'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: _hovered ? da.well : da.readingSurfaceSolid,
              borderRadius: da.borderRadiusFull,
              border: Border.all(color: da.rimFlat, width: 0.5),
              boxShadow: da.shadowOverlay,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(LucideIcons.arrowDown, size: 13, color: da.fgMuted),
                const SizedBox(width: 5),
                Text(
                  '回到最新',
                  style: da.uiTextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: da.fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
