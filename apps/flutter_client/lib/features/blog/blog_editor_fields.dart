import 'package:flutter/widgets.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';

import 'blog_pane.dart';

class BlogFieldLabel extends StatelessWidget {
  const BlogFieldLabel(this.label, {super.key, this.helper});

  final String label;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: <Widget>[
          Text(
            label,
            style: da.uiTextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: da.fg,
            ),
          ),
          if (helper case final helper?) ...<Widget>[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                helper,
                style: da.uiTextStyle(fontSize: 11.5, color: da.fgFaint),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class BlogEditorField extends StatelessWidget {
  const BlogEditorField(
    this.label,
    this.controller, {
    super.key,
    required this.enabled,
    required this.onChanged,
    this.helper,
    this.placeholder,
    this.maxLines = 1,
    this.readOnly = false,
    this.inputKey,
  });

  final String label;
  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onChanged;
  final String? helper;
  final String? placeholder;
  final int maxLines;
  final bool readOnly;
  final Key? inputKey;

  @override
  Widget build(BuildContext context) {
    final placeholder = this.placeholder;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          BlogFieldLabel(label, helper: helper),
          ShadInput(
            key: inputKey,
            decoration: maxLines > 1
                ? ShadTheme.of(context).textareaTheme.decoration
                : null,
            controller: controller,
            readOnly: readOnly,
            enabled: enabled,
            maxLines: maxLines,
            minLines: maxLines > 1 ? maxLines : 1,
            placeholder: placeholder != null ? Text(placeholder) : null,
            onChanged: (_) => onChanged(),
          ),
        ],
      ),
    );
  }
}

class BlogStickyFooter extends StatelessWidget {
  const BlogStickyFooter({
    super.key,
    required this.dirty,
    required this.unsavedLabel,
    required this.actions,
  });

  final bool dirty;
  final String unsavedLabel;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final compactViewport = isCompactViewport(context);
    return Container(
      decoration: BoxDecoration(
        color: da.readingSurfaceSolid,
        border: Border(top: BorderSide(color: da.hairline, width: 0.5)),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: BlogPane.inset(compactViewport),
        vertical: 10,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: BlogPane.maxWidth),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final status = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DaBreathingDot(color: da.accentFg, size: 7),
                  const SizedBox(width: 7),
                  Text(
                    unsavedLabel,
                    style: da.uiTextStyle(fontSize: 12.5, color: da.accentFg),
                  ),
                ],
              );
              final compact = constraints.maxWidth < 480;
              final buttons = Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [if (compact && dirty) status, ...actions],
              );
              if (compact) return buttons;
              return Row(
                children: [
                  if (dirty) status,
                  Expanded(child: buttons),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
