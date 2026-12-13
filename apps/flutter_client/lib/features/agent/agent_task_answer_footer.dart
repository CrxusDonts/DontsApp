// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_citations.dart';
import 'agent_timeline_read.dart';

/// Only verified sources listed on this task may be opened. The index is
/// assigned before filtering so the numbers still match the answer.
class AgentTaskAnswerFooter extends StatefulWidget {
  const AgentTaskAnswerFooter({
    super.key,
    this.completedAnswerActions,
    required this.usedSources,
    this.answerText = '',
    required this.onShowMaterial,
  });

  final Widget? completedAnswerActions;
  final List<Map<String, dynamic>> usedSources;
  final String answerText;
  final ValueChanged<Map<String, dynamic>> onShowMaterial;

  @override
  State<AgentTaskAnswerFooter> createState() => _AnswerFooterState();
}

class _AnswerFooterState extends State<AgentTaskAnswerFooter> {
  bool _expanded = false;
  String? _filter;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final sources = orderAgentUsedSources(
      widget.answerText,
      widget.usedSources,
    );
    final descriptions = sources.map(describeAgentCitationSource).toList();
    final filters = descriptions.map((d) => d.typeLabel).toSet();
    final selected = filters.contains(_filter) ? _filter : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        ?widget.completedAnswerActions,
        if (sources.isNotEmpty) ...[
          Semantics(
            expanded: _expanded,
            button: true,
            child: Material(
              color: da.well,
              borderRadius: da.borderRadiusFull,
              child: InkWell(
                key: const ValueKey('agent-sources-toggle'),
                borderRadius: da.borderRadiusFull,
                onTap: () {
                  const AgentTimelineRead().dispatch(context);
                  setState(() => _expanded = !_expanded);
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 10, 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      ExcludeSemantics(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 2,
                          children: [
                            for (final meta in descriptions.take(3))
                              _SourceMark(type: meta.typeLabel, small: true),
                          ],
                        ),
                      ),
                      Flexible(
                        child: Text(
                          '本回答引用了 ${sources.length} 份来源',
                          style: da.uiTextStyle(
                            fontSize: 12.5,
                            color: da.ink2,
                          ),
                        ),
                      ),
                      AnimatedRotation(
                        turns: _expanded ? 0.5 : 0,
                        duration: DaMotion.panelOf(context),
                        curve: DaMotion.curve,
                        child: Icon(
                          LucideIcons.chevronDown,
                          size: 14,
                          color: da.ink2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          DaAnimatedDisclosure(
            expanded: _expanded,
            child: !_expanded
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 2,
                    children: [
                      if (filters.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final filter in <String?>[null, ...filters])
                                _SourceFilter(
                                  label: filter ?? '全部',
                                  selected: selected == filter,
                                  onTap: () => setState(() => _filter = filter),
                                ),
                            ],
                          ),
                        ),
                      for (final (index, meta) in descriptions.indexed)
                        if (selected == null || selected == meta.typeLabel)
                          _SourceRow(
                            number: index + 1,
                            description: meta,
                            onTap: () => widget.onShowMaterial(sources[index]),
                          ),
                    ],
                  ),
          ),
        ],
      ],
    );
  }
}

class _SourceFilter extends StatelessWidget {
  const _SourceFilter({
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
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? da.accentSoft : da.surface,
        shape: StadiumBorder(
          side: BorderSide(color: selected ? da.amber : da.hairline),
        ),
        child: InkWell(
          key: ValueKey('agent-source-filter-$label'),
          onTap: onTap,
          borderRadius: da.borderRadiusFull,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
            child: Text(
              label,
              style: da.uiTextStyle(
                fontSize: 12.5,
                color: selected ? da.accentFg : da.ink2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.number,
    required this.description,
    required this.onTap,
  });
  final int number;
  final AgentCitationDescription description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final secondary = da.uiTextStyle(
      fontSize: 12,
      height: 1.45,
      color: da.ink2,
    );
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: ValueKey('agent-source-row-$number'),
        onTap: onTap,
        hoverColor: da.well,
        borderRadius: da.borderRadiusRibbon,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
          child: Row(
            spacing: 10,
            children: [
              _SourceMark(type: description.typeLabel),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      description.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: da.uiTextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: da.ink,
                      ),
                    ),
                    if (description.detail case final detail?)
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: secondary,
                      ),
                    if (description.excerpt case final excerpt?)
                      Text(
                        excerpt,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: secondary,
                      ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: da.well,
                  borderRadius: da.borderRadiusTrack,
                ),
                child: Text(
                  '$number',
                  style: da.tabularTextStyle(fontSize: 11, color: da.ink2),
                ),
              ),
              Icon(LucideIcons.arrowUpRight, size: 14, color: da.ink2),
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceMark extends StatelessWidget {
  const _SourceMark({required this.type, this.small = false});
  final String type;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final (icon, color) = switch (type) {
      '网页' => (LucideIcons.globe, da.amber),
      '收集' => (LucideIcons.inbox, da.codeKeyword),
      '文档' => (LucideIcons.fileText, da.success),
      _ => (LucideIcons.bookOpen, da.ink2),
    };
    return Container(
      width: small ? 18 : 22,
      height: small ? 18 : 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        borderRadius: small ? da.borderRadiusFull : da.borderRadiusRibbon,
      ),
      child: Icon(
        icon,
        size: small ? 11 : 13,
        color: ThemeData.estimateBrightnessForColor(color) == Brightness.dark
            ? Colors.white
            : Colors.black,
      ),
    );
  }
}
