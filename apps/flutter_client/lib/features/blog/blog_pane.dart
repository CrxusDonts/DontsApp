import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';

/// Align the heading, filters, cards and fixed footer as tabs change. The
/// scroll area still spans the workspace so a trackpad works in the margins.
class BlogPane extends StatelessWidget {
  const BlogPane({
    super.key,
    required this.title,
    required this.description,
    required this.children,
    this.hasFooter = false,
    this.lazy = false,
  });

  static const maxWidth = 760.0;
  static double inset(bool compact) => compact ? 16 : 36;

  final String title, description;
  final List<Widget> children;
  final bool hasFooter, lazy;

  @override
  Widget build(BuildContext context) {
    final compact = isCompactViewport(context);
    final content = [
      SettingsSectionHeader(title: title, description: description),
      ...children,
    ];
    return LayoutBuilder(
      builder: (context, bounds) {
        final side = math.max(inset(compact), (bounds.maxWidth - maxWidth) / 2);
        final padding = EdgeInsets.fromLTRB(
          side,
          compact ? 18 : 28,
          side,
          compact ? (hasFooter ? 18 : 108) : 28,
        );
        // Share lists may be long. Keep form fields mounted when scrolling.
        if (lazy) return ListView(padding: padding, children: content);
        return SingleChildScrollView(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: content,
          ),
        );
      },
    );
  }
}

/// Reflow without replacing the search field and losing its focus or IME
/// composition when the desktop window is resized.
class BlogListFilters<T> extends StatelessWidget {
  const BlogListFilters({
    super.key,
    required this.search,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.selectKey,
    this.action,
  });

  final Widget search;
  final Key? selectKey;
  final String label;
  final T value;
  final List<DaSelectOption<T>> options;
  final ValueChanged<T?> onChanged;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, bounds) {
        final textWidth = MediaQuery.textScalerOf(context).scale(13) * 6;
        final controlWidth =
            math.max(160.0, textWidth + 82) + (action == null ? 0 : 44);
        final stacked = bounds.maxWidth < controlWidth + 256;
        final controls = stacked ? bounds.maxWidth : controlWidth;
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.start,
          spacing: 12,
          runSpacing: 8,
          children: [
            SizedBox(
              width: stacked
                  ? bounds.maxWidth
                  : bounds.maxWidth - controls - 12,
              child: search,
            ),
            SizedBox(
              width: controls,
              child: Row(
                children: [
                  Expanded(
                    child: DaSelect<T>(
                      key: selectKey,
                      semanticLabel: label,
                      value: value,
                      onChanged: onChanged,
                      options: options,
                    ),
                  ),
                  if (action != null) ...[const SizedBox(width: 8), action!],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
