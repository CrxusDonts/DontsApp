import 'package:flutter/widgets.dart';

import 'da_tokens.dart';

/// Monospace keyboard shortcut badge (`@dontsapp/ui/kit/kbd`, 8px well pill).
class DaKbd extends StatelessWidget {
  const DaKbd(this.label, {super.key, this.fontSize = 11}) : keys = null;

  /// Renders a sequence of individual key caps with tight spacing.
  const DaKbd.combo(this.keys, {super.key, this.fontSize = 11}) : label = null;

  final String? label;
  final List<String>? keys;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final items = keys ?? <String>[label!];
    if (items.length == 1) {
      return _buildCap(da, items.first);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (var i = 0; i < items.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 3),
          _buildCap(da, items[i]),
        ],
      ],
    );
  }

  Widget _buildCap(DaTokens da, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: da.well,
        borderRadius: da.borderRadiusRibbon,
      ),
      child: Text(
        text,
        style: da.monoTextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w500,
          height: 1.2,
          color: da.ink2,
        ),
      ),
    );
  }
}
