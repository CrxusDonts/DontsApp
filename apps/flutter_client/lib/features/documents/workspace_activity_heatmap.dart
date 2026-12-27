import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart' show LucideIcons;

import '../../ui/core/ui_core.dart';
import 'workspace_activity_controls.dart';
import 'workspace_activity_curve.dart';
import 'workspace_activity_data.dart';

class WorkspaceActivityHeatmap extends StatelessWidget {
  const WorkspaceActivityHeatmap({
    super.key,
    required this.compact,
    required this.currentYear,
    required this.days,
    required this.selected,
    required this.countsOn,
    required this.expanded,
    required this.onToggleDetails,
    required this.onSelect,
    required this.onPrevious,
    required this.onNext,
  });

  final bool compact;
  final bool expanded;
  final VoidCallback onToggleDetails;
  final int currentYear;
  final List<DateTime> days;
  final DateTime selected;
  final WorkspaceActivityCounts Function(DateTime) countsOn;
  final ValueChanged<DateTime> onSelect;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final showYear =
        days.first.year != currentYear || days.last.year != currentYear;
    final start = activityDateLabel(days.first, includeYear: showYear);
    final end = activityDateLabel(days.last, includeYear: showYear);
    final detail = countsOn(selected).description;
    final selectedLabel = activityDateLabel(
      selected,
      includeYear: selected.year != currentYear,
    );
    final selectedIndex = math.max(0, days.indexOf(selected));
    final scores = <int>[for (final day in days) _dayTotalScore(countsOn(day))];
    final tickHeight = MediaQuery.textScalerOf(context).scale(11) + 5;
    final gap = compact ? 5.0 : 3.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '$start–$end',
                style: da.tabularTextStyle(
                  fontSize: 12,
                  color: da.ink2,
                  height: 1.25,
                ),
              ),
            ),
            WorkspaceActivityArrow(
              label: '上一段日期',
              icon: LucideIcons.chevronLeft,
              onPressed: onPrevious,
            ),
            WorkspaceActivityArrow(
              label: '下一段日期',
              icon: LucideIcons.chevronRight,
              onPressed: onNext,
            ),
          ],
        ),
        const SizedBox(height: 6),
        DecoratedBox(
          decoration: BoxDecoration(
            color: da.well.withValues(alpha: 0.78),
            borderRadius: da.borderRadiusFull,
          ),
          child: Padding(
            padding: const EdgeInsets.only(left: 14, right: 6),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    container: true,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            selectedLabel,
                            style: da.tabularTextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: da.ink,
                            ),
                          ),
                          if (detail.isNotEmpty)
                            Text(
                              detail,
                              style: da.tabularTextStyle(
                                fontSize: 12,
                                color: da.ink2,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: da.ink,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    minimumSize: const Size(44, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: const StadiumBorder(),
                  ),
                  onPressed: onToggleDetails,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        expanded ? '收起当天' : '查看当天',
                        style: da.uiTextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: da.ink,
                        ),
                      ),
                      const SizedBox(width: 2),
                      DaDisclosureChevron(
                        expanded: expanded,
                        size: 13,
                        color: da.ink3,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        WorkspaceActivityCurve(
          tokens: da,
          compact: compact,
          days: days,
          scores: scores,
          selectedIndex: selectedIndex,
          onSelectIndex: (index) => onSelect(days[index]),
        ),
        const SizedBox(height: 6),
        Focus(
          onKeyEvent: (node, event) {
            if (event is KeyUpEvent) return KeyEventResult.ignored;
            final day = switch (event.logicalKey) {
              LogicalKeyboardKey.arrowLeft => selected.subtract(
                const Duration(days: 1),
              ),
              LogicalKeyboardKey.arrowRight => selected.add(
                const Duration(days: 1),
              ),
              LogicalKeyboardKey.home => days.first,
              LogicalKeyboardKey.end => days.last,
              _ => null,
            };
            if (day == null) return KeyEventResult.ignored;
            onSelect(day);
            return KeyEventResult.handled;
          },
          child: Builder(
            builder: (context) {
              final focus = Focus.of(context);
              return Semantics(
                container: true,
                label: '活动轨迹',
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (index, day) in days.indexed)
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            right: index == days.length - 1 ? 0 : gap,
                          ),
                          child: _ActivityDayCell(
                            date: day,
                            counts: countsOn(day),
                            selected: day == selected,
                            focused: focus.hasFocus && day == selected,
                            compact: compact,
                            showTick:
                                compact ||
                                index == days.length - 1 ||
                                (index % 7 == 0 && days.length - index > 2),
                            tickHeight: tickHeight,
                            onSelect: () {
                              focus.requestFocus();
                              onSelect(day);
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  static int _dayTotalScore(WorkspaceActivityCounts counts) {
    final writing = counts.writing ?? 0;
    final agent = counts.activeConversations ?? 0;
    return writing + agent;
  }
}

class _ActivityDayCell extends StatelessWidget {
  const _ActivityDayCell({
    required this.date,
    required this.counts,
    required this.selected,
    required this.focused,
    required this.compact,
    required this.showTick,
    required this.tickHeight,
    required this.onSelect,
  });

  final DateTime date;
  final WorkspaceActivityCounts counts;
  final bool selected;
  final bool focused;
  final bool compact;
  final bool showTick;
  final double tickHeight;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final label = [
      activityDateKey(date),
      if (counts.description.isNotEmpty) counts.description,
    ].join('，');
    final writingBarHeight = compact ? 10.0 : 12.0;
    const agentBarHeight = 5.0;

    return Semantics(
      key: ValueKey('activity-day-${activityDateKey(date)}'),
      button: true,
      selected: selected,
      label: label,
      onTap: onSelect,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: DaPressFeedback(
          variant: DaPressVariant.capsule,
          onTap: onSelect,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _bar(
                da,
                counts.writing,
                height: writingBarHeight,
                writing: true,
                highlight: selected,
              ),
              const SizedBox(height: 3),
              _bar(
                da,
                counts.activeConversations,
                height: agentBarHeight,
                writing: false,
                highlight: false,
              ),
              SizedBox(
                height: tickHeight,
                child: showTick
                    ? Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            compact
                                ? '${date.day}'
                                : '${date.month}.${daPad2(date.day)}',
                            style: da.tabularTextStyle(
                              fontSize: 10.5,
                              color: selected ? da.ink : da.ink2,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bar(
    DaTokens da,
    int? count, {
    required double height,
    required bool writing,
    required bool highlight,
  }) {
    if (count == null) return SizedBox(height: height);
    final Color fill;
    if (writing) {
      fill = switch (count) {
        0 => da.well,
        1 => da.action.withValues(alpha: 0.55),
        2 => da.action.withValues(alpha: 0.85),
        3 => da.accentFg.withValues(alpha: 0.78),
        _ => da.accentFg,
      };
    } else {
      fill = switch (count) {
        0 => da.well,
        1 => da.ink3.withValues(alpha: 0.65),
        2 => da.ink2.withValues(alpha: 0.65),
        3 => da.ink2.withValues(alpha: 0.90),
        _ => da.ink,
      };
    }
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: da.borderRadiusTrack,
        border: highlight
            ? Border.all(
                color: focused
                    ? da.accentFg
                    : da.accentFg.withValues(alpha: 0.85),
                width: focused ? 2.0 : 1.5,
              )
            : null,
      ),
    );
  }
}
