import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';

/// The header stays in the transcript when the detailed steps are folded.
class AgentExecutionHeader extends StatelessWidget {
  const AgentExecutionHeader({
    super.key,
    required this.status,
    required this.running,
    this.moving = true,
    required this.title,
    required this.expanded,
    required this.onToggle,
    required this.activeMillis,
    required this.stepCount,
  });

  final Object? status;
  final bool running;
  final bool moving;
  final Widget title;
  final bool expanded;
  final VoidCallback? onToggle;
  final int? activeMillis;
  final int stepCount;

  @override
  Widget build(BuildContext context) {
    final kb = context.kb;
    final mark = switch (status) {
      'completed' => Icon(LucideIcons.circleCheck, size: 18, color: kb.success),
      'cancelled' => Icon(LucideIcons.ban, size: 18, color: kb.ink2),
      'blocked' || 'waiting_confirmation' => Icon(
        LucideIcons.clock,
        size: 18,
        color: kb.warning,
      ),
      _ when running && moving => Container(
        width: 18,
        height: 18,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: kb.accentSoft),
        child: KbSpinner(size: 14, color: kb.amber),
      ),
      _ => Icon(LucideIcons.history, size: 18, color: kb.ink2),
    };
    return Semantics(
      button: onToggle != null,
      expanded: onToggle == null ? null : expanded,
      label: '执行过程',
      child: InkWell(
        key: onToggle == null ? null : const ValueKey('agent-execution-toggle'),
        borderRadius: kb.borderRadiusRibbon,
        onTap: onToggle,
        child: Container(
          constraints: BoxConstraints(
            minHeight: isCompactViewport(context) ? 44 : 34,
          ),
          padding: const EdgeInsets.symmetric(vertical: 6),
          alignment: Alignment.centerLeft,
          child: Row(
            spacing: 10,
            children: [
              mark,
              Expanded(child: title),
              if (running)
                _ElapsedLabel(activeMillis: activeMillis)
              else if (stepCount > 0)
                Text(
                  '$stepCount 步',
                  style: kb.tabularTextStyle(fontSize: 12.5, color: kb.ink2),
                ),
              if (onToggle != null)
                AnimatedRotation(
                  turns: expanded ? .25 : 0,
                  duration: KbMotion.viewOf(context),
                  curve: KbMotion.easeOut,
                  child: Icon(
                    LucideIcons.chevronRight,
                    size: 14,
                    color: kb.ink2,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Accumulate only live time between authoritative usage samples. Resumed
/// tasks may have spent hours waiting for the user since their start time.
class _ElapsedLabel extends StatefulWidget {
  const _ElapsedLabel({required this.activeMillis});
  final int? activeMillis;

  @override
  State<_ElapsedLabel> createState() => _ElapsedLabelState();
}

class _ElapsedLabelState extends State<_ElapsedLabel> {
  final _sinceSample = Stopwatch()..start();
  Timer? _timer;

  @override
  void didUpdateWidget(_ElapsedLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeMillis != widget.activeMillis) _sinceSample.reset();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _timer?.cancel();
    if (KbMotion.shouldAnimateAmbient(context)) {
      _timer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => setState(() {}),
      );
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ms = (widget.activeMillis ?? 0) + _sinceSample.elapsedMilliseconds;
    final kb = context.kb;
    return Text(
      '${ms ~/ 1000} 秒',
      style: kb.tabularTextStyle(fontSize: 13, color: kb.ink2),
    );
  }
}
