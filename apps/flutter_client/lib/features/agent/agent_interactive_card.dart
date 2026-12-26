// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_interactive_model.dart';

class AgentInteractiveFollowUp extends Notification {
  const AgentInteractiveFollowUp(this.text);
  final String text;
}

class AgentInteractiveCard extends StatefulWidget {
  const AgentInteractiveCard({super.key, required this.model});
  final AgentInteractiveModel model;

  @override
  State<AgentInteractiveCard> createState() => _AgentInteractiveCardState();
}

class _AgentInteractiveCardState extends State<AgentInteractiveCard> {
  final _choice = ValueNotifier(0);
  Route<String>? _expanded;

  @override
  void didUpdateWidget(AgentInteractiveCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.model.title != oldWidget.model.title ||
        _choice.value >= widget.model.options.length) {
      _choice.value = 0;
    }
  }

  @override
  void dispose() {
    // The full-screen panel shares this answer's state and must not outlive
    // it when the conversation or authenticated owner is removed.
    final route = _expanded;
    if (route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    _choice.dispose();
    super.dispose();
  }

  Future<void> _expand() async {
    if (_expanded != null) return;
    final route = MaterialPageRoute<String>(
      fullscreenDialog: true,
      builder: (context) => Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '关闭交互演示',
            icon: const Icon(LucideIcons.x),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: const Text('交互演示'),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: _panel(
                  onFollow: (text) => Navigator.of(context).pop(text),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    _expanded = route;
    final prompt = await Navigator.of(context).push(route);
    _expanded = null;
    if (mounted && prompt != null) {
      AgentInteractiveFollowUp(prompt).dispatch(context);
    }
  }

  Widget _panel({
    VoidCallback? onExpand,
    required ValueChanged<String> onFollow,
  }) => ValueListenableBuilder(
    valueListenable: _choice,
    builder: (context, selected, _) => _InteractivePanel(
      model: widget.model,
      selected: selected,
      onSelect: (index) => _choice.value = index,
      onExpand: onExpand,
      onFollow: onFollow,
    ),
  );

  @override
  Widget build(BuildContext context) => _panel(
    onExpand: _expand,
    onFollow: (text) => AgentInteractiveFollowUp(text).dispatch(context),
  );
}

class _InteractivePanel extends StatelessWidget {
  const _InteractivePanel({
    required this.model,
    required this.selected,
    required this.onSelect,
    required this.onFollow,
    this.onExpand,
  });

  final AgentInteractiveModel model;
  final int selected;
  final ValueChanged<int> onSelect;
  final ValueChanged<String> onFollow;
  final VoidCallback? onExpand;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final option = model.options[selected];
    final body = da.uiTextStyle(fontSize: 13, height: 1.5, color: da.ink2);
    final heading = da.uiTextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      color: da.ink,
    );
    return Semantics(
      container: true,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: da.readingSurfaceSolid,
          borderRadius: da.borderRadiusPanel,
          border: Border.all(color: da.hairline),
          boxShadow: da.shadowGlass,
        ),
        padding: const EdgeInsets.all(14),
        child: Column(
          spacing: 14,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(model.title, style: heading),
                      ),
                      Text(model.prompt, style: body),
                    ],
                  ),
                ),
                if (onExpand != null)
                  IconButton(
                    tooltip: '展开交互演示',
                    icon: const Icon(LucideIcons.maximize2, size: 17),
                    onPressed: onExpand,
                  ),
              ],
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: da.well,
                borderRadius: da.borderRadiusRibbon,
              ),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Wrap(
                  spacing: 3,
                  runSpacing: 3,
                  children: [
                    for (final (index, item) in model.options.indexed)
                      Semantics(
                        selected: index == selected,
                        child: TextButton(
                          key: ValueKey('agent-interactive-option-$index'),
                          style: TextButton.styleFrom(
                            backgroundColor: index == selected
                                ? da.surface
                                : Colors.transparent,
                            foregroundColor: index == selected
                                ? da.ink
                                : da.ink2,
                            minimumSize: const Size(44, 44),
                          ),
                          onPressed: () => onSelect(index),
                          child: Text(item.label, textAlign: TextAlign.center),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  for (final path in option.paths)
                    _InteractiveFlow(path: path, steps: model.steps),
                  for (final bar in option.bars)
                    _InteractiveBar(
                      bar: bar,
                      unit: model.unit!,
                      maximum: model.maximum,
                    ),
                  Divider(color: da.hairline, height: 1),
                  Text(option.summary, style: heading),
                  Text(option.reason, style: body),
                ],
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => onFollow(
                  '关于「${model.title}」中的「${option.label}」，请进一步解释这个情况。',
                ),
                child: const Text('按这个情况追问'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InteractiveFlow extends StatelessWidget {
  const _InteractiveFlow({required this.path, required this.steps});
  final AgentInteractivePath path;
  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Text(
          path.label,
          style: da.uiTextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        LayoutBuilder(
          builder: (context, limits) {
            final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
            final columns = (limits.maxWidth / (56 * scale)).floor().clamp(
              1,
              steps.length,
            );
            final width = (limits.maxWidth - (columns - 1) * 4) / columns;
            return Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final (index, state) in path.states.indexed)
                  SizedBox(
                    width: width,
                    child: _FlowCell(label: steps[index], state: state),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _FlowCell extends StatelessWidget {
  const _FlowCell({required this.label, required this.state});
  final String label;
  final AgentInteractiveState state;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final (icon, color, status) = switch (state.tone) {
      AgentInteractiveTone.done => (LucideIcons.check, da.success, '已完成'),
      AgentInteractiveTone.next => (LucideIcons.arrowRight, da.accentFg, '下一步'),
      AgentInteractiveTone.idle => (LucideIcons.minus, da.ink2, '未执行'),
      AgentInteractiveTone.redo => (LucideIcons.rotateCcw, da.danger, '需重做'),
    };
    return Semantics(
      label: '$label，$status，${state.text}',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 62),
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 3),
        decoration: BoxDecoration(
          color: state.tone == AgentInteractiveTone.idle
              ? da.well
              : Color.alphaBlend(
                  color.withValues(alpha: 0.13),
                  da.readingSurfaceSolid,
                ),
          borderRadius: da.borderRadiusTrack,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 3,
          children: [
            Text(
              label,
              textAlign: TextAlign.center,
              style: da.uiTextStyle(fontSize: 12, color: da.ink),
            ),
            Icon(icon, size: 14, color: color),
            Text(
              state.text,
              textAlign: TextAlign.center,
              style: da.uiTextStyle(fontSize: 11, color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _InteractiveBar extends StatelessWidget {
  const _InteractiveBar({
    required this.bar,
    required this.unit,
    required this.maximum,
  });
  final AgentInteractiveBar bar;
  final String unit;
  final double maximum;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final label = '${bar.value} $unit';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 5,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          children: [
            Text(bar.label, style: da.uiTextStyle(fontSize: 13, color: da.ink)),
            Text(
              label,
              style: da.tabularTextStyle(fontSize: 13, color: da.ink2),
            ),
          ],
        ),
        Container(
          height: 8,
          alignment: AlignmentDirectional.centerStart,
          decoration: BoxDecoration(
            color: da.well,
            borderRadius: da.borderRadiusFull,
          ),
          child: FractionallySizedBox(
            widthFactor: maximum <= 0 ? 0 : bar.value / maximum,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: da.success,
                borderRadius: da.borderRadiusFull,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
