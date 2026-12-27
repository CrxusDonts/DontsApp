// Shares Flutter Material types with the workspace.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../app/workspace_theme.dart' show ensureDaShadTheme;
import '../../ui/core/ui_core.dart';

export '../../app/workspace_theme.dart' show ensureDaShadTheme;

class DocumentIconButton extends DaIconButton {
  const DocumentIconButton({
    super.key,
    required super.icon,
    required super.tooltip,
    required super.onPressed,
    bool active = false,
    Color? iconColor,
    super.busy,
    Color? activeColor,
    super.size = 30,
    super.iconSize,
  }) : super(selected: active, color: iconColor, selectedColor: activeColor);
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

/// Static dialog surface suitable for platform views.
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

/// Single-choice track with a sliding thumb.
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
