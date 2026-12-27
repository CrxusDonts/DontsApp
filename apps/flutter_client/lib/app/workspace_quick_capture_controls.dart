// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../ui/core/da_responsive.dart';
import '../ui/core/ui_core.dart';

/// An action in the quick capture toolbar with a separate touch target.
class QuickCaptureToolChip extends StatelessWidget {
  const QuickCaptureToolChip({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final fg = active ? da.accentFg : da.ink2;
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: fg,
        backgroundColor: active ? da.accentSoft : da.well,
        disabledForegroundColor: da.ink3,
        visualDensity: VisualDensity.standard,
        minimumSize: Size(0, daControlExtent(context, 32)),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        shape: RoundedRectangleBorder(borderRadius: da.borderRadiusRibbon),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: da.uiTextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14),
          const SizedBox(width: 5),
          Flexible(child: Text(label)),
        ],
      ),
    );
  }
}

/// Save or open the new capture in Agent.
class QuickCaptureActionButton extends StatelessWidget {
  const QuickCaptureActionButton({
    super.key,
    required this.label,
    required this.primary,
    required this.enabled,
    required this.onTap,
    this.icon,
    this.minWidth = 0,
  });

  final String label;
  final IconData? icon;
  final bool primary;
  final bool enabled;
  final double minWidth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final style = ButtonStyle(
      visualDensity: VisualDensity.standard,
      minimumSize: WidgetStatePropertyAll(
        Size(minWidth, daControlExtent(context, 36)),
      ),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 15, color: enabled ? da.accentFg : da.ink3),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
    final onPressed = enabled ? onTap : null;
    return primary
        ? FilledButton(style: style, onPressed: onPressed, child: content)
        : OutlinedButton(style: style, onPressed: onPressed, child: content);
  }
}

/// Inline tag input bar shown when the user toggles tags in
/// [WorkspaceQuickCaptureSheet].
class QuickCaptureTagInputRow extends StatelessWidget {
  const QuickCaptureTagInputRow({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final border = OutlineInputBorder(
      borderRadius: da.borderRadiusControl,
      borderSide: BorderSide(color: da.hairline, width: 0.5),
    );
    return Row(
      children: <Widget>[
        Expanded(
          child: TextField(
            key: const ValueKey('quick-capture-tag-input'),
            controller: controller,
            focusNode: focusNode,
            enabled: enabled,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => onSubmit(),
            style: da.uiTextStyle(fontSize: 14, color: da.ink),
            decoration: InputDecoration(
              isDense: true,
              hintText: '输入标签后回车',
              hintStyle: da.uiTextStyle(fontSize: 13.5, color: da.ink2),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 9,
              ),
              filled: true,
              fillColor: da.surface,
              border: border,
              enabledBorder: border,
            ),
          ),
        ),
        const SizedBox(width: 8),
        DaIconButton(
          key: const ValueKey('quick-capture-tag-add'),
          tooltip: '添加标签',
          icon: LucideIcons.plus,
          size: 36,
          iconSize: 16,
          onPressed: enabled ? onSubmit : null,
        ),
      ],
    );
  }
}
