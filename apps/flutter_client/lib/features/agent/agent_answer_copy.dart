import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';
import 'agent_mobile_layout.dart';

class AgentCopyButton extends StatefulWidget {
  const AgentCopyButton({
    super.key,
    required this.label,
    required this.text,
    this.size,
  });

  final String label;
  final String text;
  final double? size;

  @override
  State<AgentCopyButton> createState() => _AgentCopyButtonState();
}

class _AgentCopyButtonState extends State<AgentCopyButton> {
  Timer? _feedback;
  bool _copied = false;
  bool _hovered = false;

  @override
  void dispose() {
    _feedback?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(AgentCopyButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text) {
      _feedback?.cancel();
      _copied = false;
    }
  }

  Future<void> _copy() async {
    final text = widget.text;
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (!mounted || text != widget.text) return;
      _feedback?.cancel();
      setState(() => _copied = true);
      _feedback = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _copied = false);
      });
    } on PlatformException {
      if (mounted) {
        showDaToast(
          context,
          '无法复制${widget.label}。',
          tone: DaStatusTone.warning,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final touch = agentUsesTouchUi(context) || isCompactViewport(context);
    final dimension = widget.size ?? (touch ? 36.0 : 28.0);
    final fg = _copied
        ? da.success
        : _hovered
        ? da.fg
        : da.fgMuted;
    final label = _copied ? '已复制${widget.label}' : '复制${widget.label}';
    return Semantics(
      button: true,
      label: label,
      enabled: true,
      onTap: _copy,
      excludeSemantics: true,
      liveRegion: _copied,
      child: Tooltip(
        message: label,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: DaAnimatedSurface(
            duration: DaMotion.fadeFastOf(context),
            curve: DaMotion.tactileCurve,
            width: dimension,
            height: dimension,
            decoration: BoxDecoration(
              color: _hovered ? da.hover : Colors.transparent,
              borderRadius: da.borderRadiusRibbon,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: da.borderRadiusRibbon,
                hoverColor: Colors.transparent,
                onTap: _copy,
                child: Center(
                  child: AnimatedSwitcher(
                    duration: DaMotion.resolve(
                      context,
                      DaMotion.snappyDuration,
                    ),
                    switchInCurve: DaMotion.snappyCurve,
                    switchOutCurve: DaMotion.tactileCurve,
                    child: Icon(
                      _copied ? LucideIcons.check : LucideIcons.copy,
                      key: ValueKey(_copied),
                      color: fg,
                      size: 14,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
