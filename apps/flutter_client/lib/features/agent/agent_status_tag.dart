import 'package:flutter/widgets.dart';

import '../../ui/core/ui_core.dart';

class AgentStatusTag extends StatelessWidget {
  const AgentStatusTag({
    super.key,
    required this.label,
    this.tone = DaStatusTone.neutral,
    this.showDot = false,
    this.breathing = false,
    this.padding = const EdgeInsets.symmetric(vertical: 2, horizontal: 7),
  });

  final String label;
  final DaStatusTone tone;
  final bool showDot;
  final bool breathing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final (bg, fg) = switch (tone) {
      DaStatusTone.primary => (da.accentSoft, da.accentFg),
      DaStatusTone.neutral => (da.well, da.ink2),
      DaStatusTone.warning => (da.warningTint, da.accentFg),
      DaStatusTone.danger => (da.dangerTint, da.danger),
      DaStatusTone.success => (da.successTint, da.success),
    };
    return Container(
      constraints: const BoxConstraints(minHeight: 20),
      padding: padding,
      decoration: BoxDecoration(color: bg, borderRadius: da.borderRadiusRibbon),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot || breathing) ...[
            if (breathing)
              DaSpinner(color: fg)
            else
              DaBreathingDot(color: fg, size: 6),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: da.tabularTextStyle(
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
