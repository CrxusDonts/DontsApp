import 'dart:async';

// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';
import 'agent_status_tag.dart';
import 'agent_citation_sources.dart';
import 'agent_soft_theme.dart';
import 'agent_ui_kit.dart' show showAgentAdaptiveSheet;

export 'agent_citation_markdown.dart';
export 'agent_citation_sources.dart';

/// Hover previews don't request focus from the composer. A click pins
/// the same card while a touch opens a scrollable adaptive sheet.
class AgentInlineCitationChip extends StatefulWidget {
  const AgentInlineCitationChip({
    super.key,
    required this.number,
    required this.source,
    this.onTap,
  });

  final int number;
  final Map<String, dynamic> source;
  final VoidCallback? onTap;

  @override
  State<AgentInlineCitationChip> createState() =>
      _AgentInlineCitationChipState();
}

class _AgentInlineCitationChipState extends State<AgentInlineCitationChip> {
  final _chipFocus = FocusNode(debugLabel: 'inline citation');
  Timer? _hoverTimer;
  bool _visible = false;
  bool _pinned = false;

  @override
  void dispose() {
    _chipFocus.dispose();
    _hoverTimer?.cancel();
    super.dispose();
  }

  void _show({bool pin = false}) {
    _hoverTimer?.cancel();
    if (pin) _chipFocus.requestFocus();
    setState(() {
      _visible = true;
      _pinned = pin;
    });
  }

  void _hide() {
    _hoverTimer?.cancel();
    if (!_visible) return;
    setState(() {
      _pinned = false;
      _visible = false;
    });
  }

  void _hover(bool over) {
    _hoverTimer?.cancel();
    if (_pinned) return;
    if (over && !_visible) {
      _hoverTimer = Timer(const Duration(milliseconds: 220), _show);
    } else if (!over && _visible) {
      _hoverTimer = Timer(const Duration(milliseconds: 180), _hide);
    }
  }

  Widget _buildPreviewContent(
    BuildContext context,
    AgentCitationDescription meta, {
    required VoidCallback onDismiss,
  }) {
    final da = context.da;
    final compact = isCompactViewport(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: da.well,
                borderRadius: da.borderRadiusRibbon,
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  '${widget.number}',
                  style: da.monoTextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: da.fg,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                meta.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: da.uiTextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                  color: da.fg,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            AgentStatusTag(label: meta.typeLabel, tone: DaStatusTone.neutral),
            if (meta.detail case final detail? when detail.isNotEmpty)
              Text(
                detail,
                style: da.uiTextStyle(fontSize: 12, color: da.fgMuted),
              ),
          ],
        ),
        if (meta.excerpt case final excerpt?
            when excerpt.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          Text(
            excerpt,
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
            style: da.uiTextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: da.fgMuted,
            ),
          ),
        ],
        if (widget.onTap != null) ...<Widget>[
          const SizedBox(height: 12),
          SizedBox(
            height: compact ? 44 : null,
            child: ShadButton.outline(
              key: const ValueKey('agent-citation-open-source'),
              size: compact ? ShadButtonSize.regular : ShadButtonSize.sm,
              onPressed: () {
                onDismiss();
                widget.onTap!();
              },
              leading: const Icon(LucideIcons.externalLink, size: 13.5),
              child: const Text('查看来源'),
            ),
          ),
        ],
      ],
    );
  }

  void _openMobileSheet(BuildContext context, AgentCitationDescription meta) {
    showAgentAdaptiveSheet<void>(
      context: context,
      title: '引用来源',
      scrollable: true,
      builder: (sheetContext) => _buildPreviewContent(
        sheetContext,
        meta,
        onDismiss: () {
          if (sheetContext.mounted) Navigator.of(sheetContext).pop();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final compact = isCompactViewport(context);
    final meta = describeAgentCitationSource(widget.source);
    final highlighted = _visible;

    final pill = DaAnimatedSurface(
      duration: DaMotion.fadeFastOf(context),
      curve: DaMotion.tactileCurve,
      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: highlighted ? da.accentSoft : da.well,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Center(
        widthFactor: 1.0,
        heightFactor: 1.0,
        child: Text(
          '${widget.number}',
          style: da
              .monoTextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                height: 1.0,
                color: highlighted ? da.accentFg : da.ink2,
              )
              .copyWith(
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
        ),
      ),
    );

    final tapTarget = Semantics(
      label: '引用 ${widget.number}，${meta.tooltipMessage}',
      button: true,
      expanded: compact ? null : _visible,
      child: InkWell(
        focusNode: _chipFocus,
        borderRadius: da.borderRadiusTrack,
        onTap: () {
          if (compact) {
            _openMobileSheet(context, meta);
          } else if (_pinned) {
            _hide();
          } else {
            _show(pin: true);
          }
        },
        onHover: compact ? null : _hover,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
          child: pill,
        ),
      ),
    );
    if (compact) return tapTarget;
    return CallbackShortcuts(
      bindings: {
        if (_visible) const SingleActivator(LogicalKeyboardKey.escape): _hide,
      },
      child: TapRegion(
        groupId: this,
        onTapOutside: (_) => _hide(),
        child: ShadPortal(
          visible: _visible,
          anchor: const ShadAnchorAuto(
            offset: Offset(0, 4),
            fallback: ShadAnchorAuto(
              offset: Offset(0, -4),
              followerAnchor: Alignment.topCenter,
              targetAnchor: Alignment.topCenter,
            ),
          ),
          portalBuilder: (portalContext) => TapRegion(
            groupId: this,
            child: MouseRegion(
              onEnter: (_) => _hover(true),
              onExit: (_) => _hover(false),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 310,
                  maxHeight: MediaQuery.sizeOf(portalContext).height * .65,
                ),
                child: AgentSoftPanel(
                  floating: true,
                  padding: const EdgeInsets.all(16),
                  child: SingleChildScrollView(
                    child: _buildPreviewContent(
                      portalContext,
                      meta,
                      onDismiss: _hide,
                    ),
                  ),
                ),
              ),
            ),
          ),
          child: tapTarget,
        ),
      ),
    );
  }
}
