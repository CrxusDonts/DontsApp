// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'da_tokens.dart';

/// Keep field names readable while editing, including multi-line values.
class DaLabeledField extends StatelessWidget {
  const DaLabeledField({
    super.key,
    required this.label,
    required this.child,
    this.trailing,
    this.expand = false,
  });

  final String label;
  final Widget child;
  final Widget? trailing;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final field = Semantics(label: label, child: child);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: trailing == null
              ? DaFieldLabel(label)
              : Row(
                  children: [
                    Expanded(child: DaFieldLabel(label)),
                    Padding(
                      padding: const EdgeInsets.only(left: 6, bottom: 5),
                      child: trailing,
                    ),
                  ],
                ),
        ),
        if (expand) Expanded(child: field) else field,
      ],
    );
  }
}

class DaFieldLabel extends StatelessWidget {
  const DaFieldLabel(this.label, {super.key, this.helper});

  final String label;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: <Widget>[
          Flexible(
            child: Text(
              label,
              style: da.uiTextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: da.fg,
              ),
            ),
          ),
          if (helper != null) ...<Widget>[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                helper!,
                style: da.uiTextStyle(fontSize: 11.5, color: da.fgFaint),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
