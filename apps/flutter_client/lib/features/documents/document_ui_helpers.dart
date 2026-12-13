// Shares Flutter Material types with the workspace.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../app/workspace_theme.dart' show ensureDaShadTheme;
import '../../ui/core/ui_core.dart';

export '../../app/workspace_theme.dart' show ensureDaShadTheme;

/// Quiet Native circular icon button with `well` active pill, amber active
/// tint, `scale 0.97 + opacity 0.7` press feedback, and accessible [Tooltip].
class DocumentIconButton extends StatefulWidget {
  const DocumentIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
    this.iconColor,
    this.busy = false,
    this.activeColor,
    this.size = 30,
    this.iconSize = 16,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;
  final Color? iconColor;
  final bool busy;
  final Color? activeColor;
  final double size;
  final double iconSize;

  @override
  State<DocumentIconButton> createState() => _DocumentIconButtonState();
}

class _DocumentIconButtonState extends State<DocumentIconButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final enabled = widget.onPressed != null;
    final bg = widget.active
        ? da.well
        : (_hovered && enabled ? da.hover : Colors.transparent);
    final fg = !enabled
        ? da.ink3
        : widget.active
        ? (widget.activeColor ?? da.amber)
        : (widget.iconColor ?? (_hovered ? da.ink : da.ink2));
    final reduced = DaMotion.isReduced(context);
    final duration = DaMotion.fastOf(context);

    final button = DaAnimatedSurface(
      duration: duration,
      curve: DaMotion.curve,
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(color: bg, borderRadius: da.borderRadiusFull),
      alignment: Alignment.center,
      child: widget.busy
          ? DaSpinner(color: fg)
          : Icon(widget.icon, size: widget.iconSize, color: fg),
    );

    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        selected: widget.active,
        label: widget.tooltip,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
            onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
            onTapCancel: enabled
                ? () => setState(() => _pressed = false)
                : null,
            onTap: widget.onPressed,
            child: reduced
                ? button
                : AnimatedScale(
                    scale: _pressed ? 0.97 : 1.0,
                    duration: duration,
                    curve: DaMotion.curve,
                    child: AnimatedOpacity(
                      opacity: _pressed ? 0.7 : 1.0,
                      duration: duration,
                      curve: DaMotion.curve,
                      child: button,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Native popover/dropdown menu item with 8px ribbon highlight, bare ink2 icon,
/// and optional shortcut keycap or danger tone.
class DocumentMenuItem extends StatefulWidget {
  const DocumentMenuItem({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.shortcut,
    this.danger = false,
    this.enabled = true,
  });

  final String label;
  final VoidCallback onPressed;
  final IconData? icon;
  final String? shortcut;
  final bool danger;
  final bool enabled;

  @override
  State<DocumentMenuItem> createState() => _DocumentMenuItemState();
}

class _DocumentMenuItemState extends State<DocumentMenuItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final fg = !widget.enabled
        ? da.ink3
        : widget.danger
        ? da.danger
        : da.ink;
    final iconFg = !widget.enabled
        ? da.ink3
        : widget.danger
        ? da.danger
        : da.ink2;
    final bg = !widget.enabled || !_hovered
        ? Colors.transparent
        : widget.danger
        ? da.dangerTint
        : da.well;

    return MouseRegion(
      cursor: widget.enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? widget.onPressed : null,
        child: DaAnimatedSurface(
          duration: DaMotion.fastOf(context),
          curve: DaMotion.curve,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: da.borderRadiusRibbon,
          ),
          child: Row(
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 15, color: iconFg),
                const SizedBox(width: 9),
              ],
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: da.uiTextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w400,
                    color: fg,
                  ),
                ),
              ),
              if (widget.shortcut case final shortcut?) ...[
                const SizedBox(width: 12),
                DaKbd(shortcut),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<R?> showDocumentListDialog<R>({
  required BuildContext context,
  required String title,
  required String listLabel,
  required Future<List<dynamic>> Function() load,
  required Widget Function(BuildContext, List<dynamic>) builder,
  double width = 480,
  double height = 380,
  String closeLabel = '关闭',
}) => showDaDialog<R>(
  context: context,
  builder: (_) => DaAsyncView<List<dynamic>>(
    load: load,
    loadingLabel: '正在加载$listLabel…',
    errorLabel: '加载$listLabel失败',
    pendingFrame: (context, body) => DocumentDialogFrame(
      title: title,
      width: width,
      height: height,
      body: body,
      actions: [
        ShadButton.outline(
          onPressed: () => Navigator.pop(context),
          child: Text(closeLabel),
        ),
      ],
    ),
    builder: builder,
  ),
);

/// Native 28px WebView-safe modal dialog frame (`DaGlassPanel.reading`, zero
/// `BackdropFilter`, 0.5px top-lit white rim, `0.5px` hairline dividers).
class DocumentDialogFrame extends StatelessWidget {
  const DocumentDialogFrame({
    super.key,
    required this.title,
    this.subtitle,
    this.width = 520,
    this.height,
    this.headerTrailing,
    required this.body,
    this.actions,
  });

  final String title;
  final String? subtitle;
  final double width;
  final double? height;
  final Widget? headerTrailing;
  final Widget body;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final compact = isCompactViewport(context);
    return ensureDaShadTheme(
      context,
      child: Dialog(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        insetPadding: EdgeInsets.all(compact ? 12 : 20),
        child: DaGlassPanel.reading(
          width: width,
          height: height,
          radius: da.radiusHeroPanel,
          shadows: da.shadowOverlay,
          child: Material(
            color: Colors.transparent,
            child: Column(
              mainAxisSize: height == null
                  ? MainAxisSize.min
                  : MainAxisSize.max,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 16, 16, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: da.uiTextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                height: 1.3,
                                color: da.ink,
                              ),
                            ),
                            if (subtitle != null) ...[
                              const SizedBox(height: 3),
                              Text(
                                subtitle!,
                                style: da.uiTextStyle(
                                  fontSize: 12.5,
                                  color: da.ink2,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      ?headerTrailing,
                    ],
                  ),
                ),
                Divider(height: 0.5, thickness: 0.5, color: da.hairline),
                if (height != null)
                  Expanded(child: body)
                else
                  Flexible(child: body),
                if (actions != null && actions!.isNotEmpty) ...[
                  Divider(height: 0.5, thickness: 0.5, color: da.hairline),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 12, 22, 14),
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: actions!,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Native capsule segmented toggle (`well` track + gliding `segmentThumb` pill).
class DocumentSegmentedToggle<T> extends StatelessWidget {
  const DocumentSegmentedToggle({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final List<({T value, String label, bool enabled})> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return DaSegmentedControl<T>(
      value: value,
      fontSize: 12.5,
      options: <DaSegmentedOption<T>>[
        for (final option in options)
          DaSegmentedOption<T>(
            value: option.value,
            label: option.label,
            enabled: option.enabled,
          ),
      ],
      onChanged: onChanged,
    );
  }
}
