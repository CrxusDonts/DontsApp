// Shares Flutter Material primitives with workspace widgets.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../../ui/core/ui_core.dart';
import 'rich_block_schema.dart';

/// Multi-perspective tabbed view renderer for `dontsapp-tabs`.
class RichTabsBlock extends StatefulWidget {
  const RichTabsBlock({super.key, required this.data});

  final RichTabsData data;

  @override
  State<RichTabsBlock> createState() => _RichTabsBlockState();
}

class _RichTabsBlockState extends State<RichTabsBlock> {
  int _selectedIndex = 0;

  @override
  void didUpdateWidget(covariant RichTabsBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedIndex >= widget.data.tabs.length) {
      _selectedIndex = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final tabs = widget.data.tabs;
    final current = tabs[_selectedIndex.clamp(0, tabs.length - 1)];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (widget.data.title != null) ...<Widget>[
          Text(
            widget.data.title!,
            style: da.uiTextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: da.fg,
            ),
          ),
          const SizedBox(height: 10),
        ],
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: da.well,
            borderRadius: da.borderRadiusTile,
          ),
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            children: <Widget>[
              for (var i = 0; i < tabs.length; i++)
                _TabPill(
                  label: tabs[i].label,
                  selected: i == _selectedIndex,
                  onTap: () => setState(() => _selectedIndex = i),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (current.summary != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            margin: EdgeInsets.only(
              bottom:
                  (current.items?.isNotEmpty == true || current.body != null)
                  ? 10
                  : 0,
            ),
            decoration: BoxDecoration(
              color: da.well.withValues(alpha: 0.5),
              borderRadius: da.borderRadiusRibbon,
              border: Border.all(color: da.hairline, width: 0.5),
            ),
            child: Text(
              current.summary!,
              style: da.uiTextStyle(fontSize: 13, height: 1.55, color: da.fg),
            ),
          ),
        if (current.items case final items? when items.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(bottom: current.body != null ? 10 : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (var i = 0; i < items.length; i++)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: i == items.length - 1 ? 0 : 6,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.only(top: 7),
                          child: Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              color: da.accentFg,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            items[i],
                            style: da.uiTextStyle(
                              fontSize: 13,
                              height: 1.6,
                              color: da.fg,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (current.body != null)
          Text(
            current.body!,
            style: da.uiTextStyle(
              fontSize: 13,
              height: 1.65,
              color: da.fgMuted,
            ),
          ),
      ],
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? da.segmentThumb : Colors.transparent,
          borderRadius: da.borderRadiusSegment,
          boxShadow: selected ? da.shadowSegment : null,
        ),
        child: Text(
          label,
          style: da.uiTextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? da.fg : da.fgMuted,
          ),
        ),
      ),
    );
  }
}
