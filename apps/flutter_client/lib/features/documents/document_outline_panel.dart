import 'dart:async';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../platform/window_chrome.dart';
import '../../ui/core/ui_core.dart';
import 'document_outline.dart';
import 'document_ui_helpers.dart';

class DocumentOutlinePanel extends StatefulWidget {
  const DocumentOutlinePanel({
    super.key,
    required this.content,
    required this.onOpen,
    required this.onClose,
    this.activeBlockId,
  });

  final Map<String, dynamic> content;
  final ValueChanged<String> onOpen;
  final VoidCallback onClose;
  final String? activeBlockId;

  @override
  State<DocumentOutlinePanel> createState() => _DocumentOutlinePanelState();
}

class _DocumentOutlinePanelState extends State<DocumentOutlinePanel> {
  final Map<String, GlobalKey> _itemKeys = <String, GlobalKey>{};
  String? _localActiveBlockId;

  String? get _effectiveActiveBlockId =>
      widget.activeBlockId ?? _localActiveBlockId;

  @override
  void didUpdateWidget(covariant DocumentOutlinePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeBlockId != oldWidget.activeBlockId) {
      _localActiveBlockId = widget.activeBlockId;
      if (widget.activeBlockId case final nextId?) {
        _ensureActiveVisible(nextId);
      }
    }
  }

  void _ensureActiveVisible(String blockId) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final itemContext = _itemKeys[blockId]?.currentContext;
      if (itemContext == null) return;
      final scrollable = Scrollable.maybeOf(itemContext);
      final itemBox = itemContext.findRenderObject();
      final viewportBox = scrollable?.context.findRenderObject();
      if (itemBox is! RenderBox ||
          viewportBox is! RenderBox ||
          !itemBox.hasSize ||
          !viewportBox.hasSize) {
        return;
      }
      final topLeft = itemBox.localToGlobal(Offset.zero, ancestor: viewportBox);
      final bottom = topLeft.dy + itemBox.size.height;
      final viewportHeight = viewportBox.size.height;
      final ScrollPositionAlignmentPolicy policy;
      if (topLeft.dy < 0) {
        policy = ScrollPositionAlignmentPolicy.keepVisibleAtStart;
      } else if (bottom > viewportHeight) {
        policy = ScrollPositionAlignmentPolicy.keepVisibleAtEnd;
      } else {
        return;
      }
      unawaited(
        Scrollable.ensureVisible(
          itemContext,
          duration: DaMotion.resolve(context, DaMotion.snappyDuration),
          curve: DaMotion.snappyCurve,
          alignmentPolicy: policy,
        ),
      );
    });
  }

  void _handleSelect(String blockId) {
    if (_localActiveBlockId != blockId) {
      setState(() => _localActiveBlockId = blockId);
    }
    _ensureActiveVisible(blockId);
    widget.onOpen(blockId);
  }

  @override
  Widget build(BuildContext context) {
    final entries = deriveDocumentOutline(widget.content);
    final validIds = <String>{for (final e in entries) e.blockId};
    _itemKeys.removeWhere((id, _) => !validIds.contains(id));
    final firstLevel = entries.isEmpty
        ? 1
        : entries.map((e) => e.level).reduce(math.min);
    final activeId = _effectiveActiveBlockId;
    final activeIndex = activeId == null
        ? -1
        : entries.indexWhere((entry) => entry.blockId == activeId);
    final da = context.da;

    return ensureDaShadTheme(
      context,
      child: Material(
        color: Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WindowDragArea(
              child: Container(
                height: kMacTitlebarHeight,
                padding: const EdgeInsets.fromLTRB(16, 0, 10, 0),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: da.hairline, width: 0.5),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.listTree, size: 15, color: da.ink2),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '页面详情',
                        style: da.uiTextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                          color: da.ink,
                        ),
                      ),
                    ),
                    DocumentIconButton(
                      onPressed: widget.onClose,
                      icon: LucideIcons.x,
                      tooltip: '收起页面详情',
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  Text(
                    '目录',
                    style: da.uiTextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: da.ink2,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: da.well,
                      borderRadius: da.borderRadiusRibbon,
                    ),
                    child: Text(
                      '${entries.length}',
                      style: da.tabularTextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: da.ink2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: entries.isEmpty
                  ? const DaEmptyState(
                      icon: LucideIcons.heading,
                      title: '暂无目录',
                      description: '添加标题后将在这里显示目录。',
                      padding: EdgeInsets.all(20),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(8, 2, 8, 16),
                      child: DaSlidingTrack(
                        key: const ValueKey('document-outline-track'),
                        axis: Axis.vertical,
                        spacing: 2,
                        selectedIndex: activeIndex,
                        thumb: DecoratedBox(
                          key: const ValueKey('document-outline-active-pill'),
                          decoration: BoxDecoration(
                            color: da.well,
                            borderRadius: da.borderRadiusRibbon,
                          ),
                        ),
                        children: [
                          for (final entry in entries)
                            _OutlineEntryRow(
                              key: _itemKeys.putIfAbsent(
                                entry.blockId,
                                GlobalKey.new,
                              ),
                              entry: entry,
                              indentLevel: (entry.level - firstLevel).clamp(
                                0,
                                3,
                              ),
                              active: entry.blockId == activeId,
                              onTap: () => _handleSelect(entry.blockId),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OutlineEntryRow extends StatefulWidget {
  const _OutlineEntryRow({
    super.key,
    required this.entry,
    required this.indentLevel,
    required this.active,
    required this.onTap,
  });

  final OutlineEntry entry;
  final int indentLevel;
  final bool active;
  final VoidCallback onTap;

  @override
  State<_OutlineEntryRow> createState() => _OutlineEntryRowState();
}

class _OutlineEntryRowState extends State<_OutlineEntryRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final active = widget.active;
    final textColor = active || _hovered
        ? da.ink
        : widget.entry.level == 1
        ? da.ink
        : da.ink2;
    final overlayDuration = DaMotion.fadeOverlayOf(context);
    final snappyDuration = DaMotion.resolve(context, DaMotion.snappyDuration);

    return Semantics(
      button: true,
      selected: active,
      label: widget.entry.title,
      child: DaPressFeedback(
        focusRadius: context.da.borderRadiusRibbon,
        variant: DaPressVariant.row,
        onTap: widget.onTap,
        onHoverChanged: (v) => setState(() => _hovered = v),
        child: DaAnimatedSurface(
          duration: DaMotion.fadeFastOf(context),
          curve: DaMotion.snappyCurve,
          decoration: BoxDecoration(
            color: !active && _hovered ? da.hover : Colors.transparent,
            borderRadius: da.borderRadiusRibbon,
          ),
          padding: EdgeInsets.fromLTRB(
            10 + widget.indentLevel * 12.0,
            7,
            10,
            7,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              AnimatedOpacity(
                opacity: active ? 1.0 : 0.0,
                duration: overlayDuration,
                curve: DaMotion.snappyCurve,
                child: AnimatedScale(
                  scale: active ? 1.0 : 0.5,
                  duration: snappyDuration,
                  curve: DaMotion.snappyCurve,
                  child: Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.only(right: 7),
                    decoration: BoxDecoration(
                      color: da.accentFg,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: textColor),
                  duration: overlayDuration,
                  curve: DaMotion.snappyCurve,
                  builder: (context, color, _) => Text(
                    widget.entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: da.uiTextStyle(
                      fontSize: 13.5,
                      fontWeight: active
                          ? FontWeight.w600
                          : widget.entry.level == 1
                          ? FontWeight.w500
                          : FontWeight.w400,
                      color: color ?? textColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
