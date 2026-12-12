import 'package:flutter/widgets.dart';

import '../../ui/core/ui_core.dart';

class AgentStatusTag extends StatelessWidget {
  const AgentStatusTag({
    super.key,
    required this.label,
    this.tone = KbStatusTone.neutral,
    this.showDot = false,
    this.breathing = false,
    this.padding = const EdgeInsets.symmetric(vertical: 2, horizontal: 7),
  });

  final String label;
  final KbStatusTone tone;
  final bool showDot;
  final bool breathing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final kb = context.kb;
    final (bg, fg) = switch (tone) {
      KbStatusTone.primary => (kb.accentSoft, kb.accentFg),
      KbStatusTone.neutral => (kb.well, kb.ink2),
      KbStatusTone.warning => (kb.warningTint, kb.accentFg),
      KbStatusTone.danger => (kb.dangerTint, kb.danger),
      KbStatusTone.success => (kb.successTint, kb.success),
    };
    return Container(
      constraints: const BoxConstraints(minHeight: 20),
      padding: padding,
      decoration: BoxDecoration(color: bg, borderRadius: kb.borderRadiusRibbon),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot || breathing) ...[
            if (breathing)
              KbSpinner(color: fg)
            else
              KbBreathingDot(color: fg, size: 6),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: kb.tabularTextStyle(
                fontSize: 11.5,
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
