import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'agent_quick_menu.dart';

/// 锚定输入区，长列表与弹出的键盘不会挤动草稿或对话滚动位置。
class AgentQuickPopover extends StatefulWidget {
  const AgentQuickPopover({
    super.key,
    required this.quick,
    required this.enabled,
    required this.menu,
    required this.child,
  });

  final AgentQuickMenu quick;
  final bool enabled;
  final Widget menu;
  final Widget child;

  @override
  State<AgentQuickPopover> createState() => _AgentQuickPopoverState();
}

class _AgentQuickPopoverState extends State<AgentQuickPopover> {
  final _portal = OverlayPortalController();

  @override
  void initState() {
    super.initState();
    widget.quick.addListener(_sync);
    if (_visible) _portal.show();
  }

  bool get _visible => widget.enabled && widget.quick.trigger != null;

  @override
  void didUpdateWidget(AgentQuickPopover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.quick != widget.quick) {
      oldWidget.quick.removeListener(_sync);
      widget.quick.addListener(_sync);
    }
    _sync();
  }

  @override
  void dispose() {
    widget.quick.removeListener(_sync);
    super.dispose();
  }

  void _sync() {
    if (!mounted || _visible == _portal.isShowing) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
      return;
    }
    if (_visible) {
      _portal.show();
    } else {
      _portal.hide();
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: (_, info) {
        final anchor = MatrixUtils.transformRect(
          info.childPaintTransform,
          Offset.zero & info.childSize,
        );
        final above = anchor.top - media.padding.top - 16;
        final below =
            info.overlaySize.height -
            media.viewInsets.bottom -
            anchor.bottom -
            16;
        final upwards = above >= 260 || above >= below;
        final space = upwards ? above : below;
        if (space <= 0) return const SizedBox.shrink();
        return Positioned(
          left: anchor.left,
          width: math.min(anchor.width, 480),
          bottom: upwards ? info.overlaySize.height - anchor.top + 8 : null,
          top: upwards ? null : anchor.bottom + 8,
          child: TapRegion(
            groupId: widget.quick,
            child: TextFieldTapRegion(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: space),
                child: SingleChildScrollView(
                  clipBehavior: Clip.none,
                  primary: false,
                  child: Material(
                    type: MaterialType.transparency,
                    child: widget.menu,
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: TapRegion(
        groupId: widget.quick,
        onTapOutside: (_) {
          if (_visible) widget.quick.dismiss();
        },
        child: widget.child,
      ),
    );
  }
}
