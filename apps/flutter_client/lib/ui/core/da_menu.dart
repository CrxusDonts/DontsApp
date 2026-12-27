// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'da_icon_button.dart';
import 'da_kbd.dart';
import 'da_responsive.dart';
import 'da_tokens.dart';

/// An anchored menu keeps the trigger focusable when the overlay closes.
class DaIconMenu extends StatelessWidget {
  const DaIconMenu({
    super.key,
    required this.controller,
    required this.tooltip,
    required this.icon,
    required this.items,
    this.size = 32,
    this.iconSize = 16,
  });

  final MenuController controller;
  final String tooltip;
  final IconData icon;
  final List<Widget> items;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) => DaMenuAnchor(
    controller: controller,
    items: items,
    builder: (context, menu, focus) => DaIconButton(
      focusNode: focus,
      tooltip: tooltip,
      icon: icon,
      size: size,
      iconSize: iconSize,
      selected: menu.isOpen,
      onPressed: menu.isOpen ? menu.close : menu.open,
    ),
  );
}

/// Trailing toolbar anchors share edge clearance, text scaling and focus return.
class DaMenuAnchor extends StatefulWidget {
  const DaMenuAnchor({
    super.key,
    required this.builder,
    required this.items,
    this.controller,
    this.width = 192,
  });

  final Widget Function(BuildContext, MenuController, FocusNode) builder;
  final List<Widget> items;
  final MenuController? controller;
  final double width;

  @override
  State<DaMenuAnchor> createState() => _DaMenuAnchorState();
}

class _DaMenuAnchorState extends State<DaMenuAnchor> {
  final _trigger = FocusNode();

  @override
  void dispose() {
    _trigger.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Align the trailing edge to the trigger, leaving room for the shadow
    // even when the trigger itself is flush with the window edge.
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final width = widget.width + 112 * (textScale - 1).clamp(0, 1.5);
    return MenuAnchor(
      style: MenuStyle(
        alignment: AlignmentDirectional.bottomEnd,
        fixedSize: WidgetStatePropertyAll(Size.fromWidth(width)),
      ),
      controller: widget.controller,
      childFocusNode: _trigger,
      alignmentOffset: Offset(-width - 8, 6),
      menuChildren: widget.items,
      builder: (context, controller, _) =>
          widget.builder(context, controller, _trigger),
    );
  }
}

/// Rows rely on Flutter's MenuItemButton for arrow navigation, focus, disabled
/// items and activation. Label and accelerator stay on opposite edges.
class DaMenuItem extends StatelessWidget {
  const DaMenuItem({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.shortcut,
    this.danger = false,
    this.autofocus = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final String? shortcut;
  final bool danger;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return MenuItemButton(
      autofocus: autofocus,
      style: MenuItemButton.styleFrom(
        minimumSize: Size(168, daControlExtent(context, 36)),
        foregroundColor: danger ? da.danger : null,
        iconColor: danger ? da.danger : null,
        overlayColor: danger ? da.dangerTint : null,
      ),
      leadingIcon: Icon(icon, size: 15),
      trailingIcon: shortcut == null ? null : DaKbd(shortcut!),
      onPressed: onPressed,
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}
