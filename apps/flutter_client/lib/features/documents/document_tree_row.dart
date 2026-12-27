import 'dart:math';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import '../agent/agent_page_reference.dart';
import 'document_tree_move.dart';

class DocumentTreeRow extends StatefulWidget {
  const DocumentTreeRow({
    super.key,
    required this.item,
    required this.focus,
    required this.selected,
    required this.expanded,
    required this.onOpen,
    required this.onToggle,
    required this.onMenu,
    required this.onKey,
    required this.onBlur,
    this.onCreateChild,
    this.keyboardDrop,
    this.agentReference,
    this.touchMode = false,
    this.onTouchMenu,
  });

  final DocumentTreeItem item;
  final FocusNode focus;
  final bool selected;
  final bool expanded;
  final VoidCallback onOpen;
  final VoidCallback onToggle;
  final void Function(Offset anchor) onMenu;
  final KeyEventResult Function(KeyEvent event) onKey;
  final VoidCallback onBlur;
  final VoidCallback? onCreateChild;
  final TreeDropKind? keyboardDrop;
  final AgentPageReference? agentReference;
  final bool touchMode;
  final VoidCallback? onTouchMenu;

  @override
  State<DocumentTreeRow> createState() => _DocumentTreeRowState();
}

class _DocumentTreeRowState extends State<DocumentTreeRow>
    with AutomaticKeepAliveClientMixin<DocumentTreeRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  bool get wantKeepAlive => _focused;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (widget.touchMode) {
      return _buildTouchRow(context);
    }
    final da = context.da;
    final drop = widget.keyboardDrop;
    final item = widget.item;
    final isHighlighted = widget.selected || drop == TreeDropKind.inside;
    final mark = BorderSide(color: da.accentFg, width: 2);
    final showActions = _hovered || _focused || widget.selected;
    final fg = widget.selected || _hovered ? da.ink : da.ink2;
    final iconColor = widget.selected
        ? da.accentFg
        : _hovered
        ? da.ink
        : da.ink2;

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (active) {
          setState(() => _focused = active);
          updateKeepAlive();
          if (!active) widget.onBlur();
        },
        onKeyEvent: (_, event) => widget.focus.hasPrimaryFocus
            ? widget.onKey(event)
            : KeyEventResult.ignored,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: Semantics(
            selected: widget.selected,
            expanded: item.hasChildren ? widget.expanded : null,
            child: Focus(
              focusNode: widget.focus,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onSecondaryTapUp: (details) {
                  widget.focus.requestFocus();
                  widget.onMenu(details.globalPosition);
                },
                child: DaPressFeedback(
                  variant: DaPressVariant.row,
                  onTap: widget.onOpen,
                  child: DaAnimatedSurface(
                    duration: DaMotion.fadeFastOf(context),
                    curve: DaMotion.snappyCurve,
                    decoration: BoxDecoration(
                      color: isHighlighted
                          ? da.well
                          : (_hovered ? da.hover : Colors.transparent),
                      borderRadius: da.borderRadiusRibbon,
                      border: switch (drop) {
                        TreeDropKind.before => Border(top: mark),
                        TreeDropKind.after => Border(bottom: mark),
                        TreeDropKind.inside => Border.all(
                          color: da.accentFg.withValues(alpha: 0.65),
                          width: 1,
                        ),
                        _ =>
                          _focused
                              ? Border.all(color: da.ring, width: 1.5)
                              : null,
                      },
                    ),
                    child: Row(
                      children: [
                        SizedBox(width: min(item.depth, 8) * 16.0 + 4),
                        if (item.hasChildren)
                          SizedBox(
                            width: 20,
                            height: 28,
                            child: Tooltip(
                              message:
                                  '${widget.expanded ? '折叠' : '展开'}页面：${item.title}',
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: widget.onToggle,
                                child: Center(
                                  child: DaDisclosureChevron(
                                    expanded: widget.expanded,
                                    size: 13,
                                    color: da.ink3,
                                  ),
                                ),
                              ),
                            ),
                          )
                        else
                          const SizedBox(width: 20),
                        Icon(
                          item.hasChildren
                              ? (widget.expanded
                                    ? LucideIcons.folderOpen
                                    : LucideIcons.folder)
                              : LucideIcons.fileText,
                          size: 14,
                          color: iconColor,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: da.uiTextStyle(
                              fontSize: 13,
                              fontWeight: widget.selected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: fg,
                            ),
                          ),
                        ),
                        AnimatedSwitcher(
                          duration: DaMotion.fadeFastOf(context),
                          switchInCurve: DaMotion.snappyCurve,
                          switchOutCurve: DaMotion.tactileCurve,
                          child: showActions
                              ? Row(
                                  key: const ValueKey('tree-row-actions'),
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (widget.agentReference
                                        case final reference?)
                                      _AgentReferenceGrip(
                                        reference: reference,
                                        color: iconColor,
                                        focus: widget.focus,
                                      ),
                                    if (widget.onCreateChild
                                        case final createChild?)
                                      _TreeInlineAction(
                                        tooltip: '新建子页面：${item.title}',
                                        icon: LucideIcons.plus,
                                        color: iconColor,
                                        onTap: createChild,
                                      ),
                                    Builder(
                                      builder: (anchor) => _TreeInlineAction(
                                        tooltip: '页面操作：${item.title}',
                                        icon: LucideIcons.ellipsis,
                                        color: iconColor,
                                        onTap: () {
                                          final box =
                                              anchor.findRenderObject()!
                                                  as RenderBox;
                                          widget.onMenu(
                                            box.localToGlobal(
                                              box.size.bottomRight(Offset.zero),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                )
                              : const SizedBox.shrink(
                                  key: ValueKey('tree-row-actions-hidden'),
                                ),
                        ),
                        const SizedBox(width: 2),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTouchRow(BuildContext context) {
    final da = context.da;
    final item = widget.item;
    final indent = min(item.depth, 5) * 14.0 + 4.0;
    final iconColor = widget.selected ? da.accentFg : da.ink2;

    void openActionSheet(BuildContext triggerContext) {
      if (widget.onTouchMenu != null) {
        widget.onTouchMenu!();
        return;
      }
      final box = triggerContext.findRenderObject();
      if (box is RenderBox && box.hasSize) {
        widget.onMenu(box.localToGlobal(box.size.bottomRight(Offset.zero)));
      }
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Semantics(
        selected: widget.selected,
        expanded: item.hasChildren ? widget.expanded : null,
        child: Focus(
          focusNode: widget.focus,
          child: Builder(
            builder: (rowContext) => DaPressFeedback(
              key: ValueKey('tree-touch-row-${item.id}'),
              variant: DaPressVariant.row,
              onTap: widget.onOpen,
              onLongPress: () => openActionSheet(rowContext),
              child: DaAnimatedSurface(
                duration: DaMotion.fadeFastOf(context),
                curve: DaMotion.snappyCurve,
                decoration: BoxDecoration(
                  color: widget.selected ? da.well : Colors.transparent,
                  borderRadius: da.borderRadiusRibbon,
                ),
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    SizedBox(width: indent),
                    if (item.hasChildren)
                      SizedBox(
                        width: 44,
                        height: 44,
                        child: Tooltip(
                          message:
                              '${widget.expanded ? '折叠' : '展开'}页面：${item.title}',
                          child: GestureDetector(
                            key: ValueKey('tree-touch-toggle-${item.id}'),
                            behavior: HitTestBehavior.opaque,
                            onTap: widget.onToggle,
                            child: Center(
                              child: DaDisclosureChevron(
                                expanded: widget.expanded,
                                size: 16,
                                color: da.ink2,
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 24),
                    Icon(
                      item.hasChildren
                          ? (widget.expanded
                                ? LucideIcons.folderOpen
                                : LucideIcons.folder)
                          : LucideIcons.fileText,
                      size: 17,
                      color: iconColor,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: da.uiTextStyle(
                          fontSize: 15,
                          fontWeight: widget.selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: da.ink,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: Tooltip(
                        message: '页面操作：${item.title}',
                        child: Semantics(
                          button: true,
                          label: '页面操作：${item.title}',
                          child: Builder(
                            builder: (btnContext) => GestureDetector(
                              key: ValueKey('tree-touch-more-${item.id}'),
                              behavior: HitTestBehavior.opaque,
                              onTap: () => openActionSheet(btnContext),
                              child: Center(
                                child: Icon(
                                  LucideIcons.ellipsis,
                                  size: 17,
                                  color: da.ink3,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TreeInlineAction extends StatefulWidget {
  const _TreeInlineAction({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  State<_TreeInlineAction> createState() => _TreeInlineActionState();
}

class _TreeInlineActionState extends State<_TreeInlineAction> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        label: widget.tooltip,
        child: DaPressFeedback(
          variant: DaPressVariant.capsule,
          onTap: widget.onTap,
          onHoverChanged: (hovered) => setState(() => _hovered = hovered),
          child: DaAnimatedSurface(
            duration: DaMotion.fadeFastOf(context),
            curve: DaMotion.snappyCurve,
            width: 22,
            height: 24,
            decoration: BoxDecoration(
              color: _hovered ? da.hover : Colors.transparent,
              borderRadius: da.borderRadiusRibbon,
            ),
            alignment: Alignment.center,
            child: Icon(
              widget.icon,
              size: 13.5,
              color: _hovered ? da.ink : da.ink2,
            ),
          ),
        ),
      ),
    );
  }
}

class _AgentReferenceGrip extends StatelessWidget {
  const _AgentReferenceGrip({
    required this.reference,
    required this.color,
    required this.focus,
  });

  final AgentPageReference reference;
  final Color color;
  final FocusNode focus;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Draggable<AgentPageReference>(
      data: reference,
      maxSimultaneousDrags: 1,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: Colors.transparent,
        child: DaGlassPanel.reading(
          constraints: const BoxConstraints(maxWidth: 220),
          borderRadius: da.borderRadiusRibbon,
          shadows: da.shadowOverlay,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.fileText, size: 13, color: da.accentFg),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  reference.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: da.uiTextStyle(fontSize: 12.5, color: da.ink),
                ),
              ),
            ],
          ),
        ),
      ),
      child: Tooltip(
        message: '拖拽到 Agent 输入框引用页面：${reference.title}',
        child: GestureDetector(
          onTap: focus.requestFocus,
          excludeFromSemantics: true,
          child: MouseRegion(
            cursor: SystemMouseCursors.grab,
            child: SizedBox(
              width: 18,
              height: 26,
              child: Icon(LucideIcons.gripVertical, size: 13, color: color),
            ),
          ),
        ),
      ),
    );
  }
}
