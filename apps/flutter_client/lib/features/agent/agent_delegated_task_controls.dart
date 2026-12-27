// Shares Flutter Material primitives with the task timeline.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../ui/core/ui_core.dart';

/// The segmented track measures iteration budget consumed, not an
/// estimated percentage of the task's remaining work.
class AgentIterationMeter extends StatelessWidget {
  const AgentIterationMeter({
    super.key,
    required this.count,
    required this.limit,
    required this.color,
  });

  final int count, limit;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final ratio = (count / limit).clamp(0.0, 1.0);
    final sections = limit.clamp(1, 12);
    final label = '已使用 $count / $limit 轮';
    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
        child: Row(
          spacing: 3,
          children: [
            for (int i = 0; i < sections; i++)
              Expanded(
                child: ClipRRect(
                  borderRadius: context.da.borderRadiusTrack,
                  child: ColoredBox(
                    color: color.withValues(alpha: .14),
                    child: AnimatedFractionallySizedBox(
                      duration: DaMotion.resolve(
                        context,
                        DaMotion.fluidDuration,
                      ),
                      curve: DaMotion.fluidCurve,
                      alignment: Alignment.centerLeft,
                      widthFactor: (ratio * sections - i).clamp(0.0, 1.0),
                      child: Container(height: 8, color: color),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class AgentDelegatedQuickAction extends StatefulWidget {
  const AgentDelegatedQuickAction({
    super.key,
    required this.label,
    required this.foreground,
    required this.hoverForeground,
    required this.background,
    required this.hoverBackground,
    required this.compact,
    this.busy = false,
    this.onTap,
  });

  final String label;
  final Color foreground;
  final Color hoverForeground;
  final Color background;
  final Color hoverBackground;
  final bool compact;
  final bool busy;
  final VoidCallback? onTap;

  @override
  State<AgentDelegatedQuickAction> createState() =>
      _AgentDelegatedQuickActionState();
}

class _AgentDelegatedQuickActionState extends State<AgentDelegatedQuickAction> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final enabled = widget.onTap != null;
    final fg = !enabled
        ? da.ink3
        : _hovered
        ? widget.hoverForeground
        : widget.foreground;
    final bg = _hovered && enabled ? widget.hoverBackground : widget.background;

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // Absorb taps even while disabled/busy so tapping does not bubble to the row.
          onTap: widget.onTap ?? () {},
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: widget.compact ? 44 : 24,
              minWidth: widget.compact ? 44 : 0,
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: da.borderRadiusRibbon,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3.5,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (widget.busy) ...<Widget>[
                        DaSpinner(size: 10, color: fg),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        widget.label,
                        maxLines: 1,
                        style: da.uiTextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          height: 1.2,
                          color: fg,
                        ),
                      ),
                    ],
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
