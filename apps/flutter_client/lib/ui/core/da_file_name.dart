import 'package:flutter/widgets.dart';

/// Keeps the extension visible when several attachments share the same prefix.
/// A long suffix, a dotfile or a very narrow slot uses the normal text fallback.
class DaFileName extends StatelessWidget {
  const DaFileName(
    this.name, {
    super.key,
    required this.style,
    this.suffix = '',
  });

  final String name;
  final String suffix;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final dot = name.lastIndexOf('.');
    final display = name + suffix;
    final full = Text(
      display,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    final hasExtension =
        dot > name.lastIndexOf('/') + 1 &&
        dot < name.length - 1 &&
        name.length - dot <= 11;
    if (!hasExtension && suffix.isEmpty) return full;
    final split = hasExtension ? dot : name.length;
    final ending = display.substring(split);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth) return full;
        double width(String value) => TextPainter.computeWidth(
          text: TextSpan(
            text: value,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        );
        if (width(display) <= constraints.maxWidth ||
            width('…$ending') > constraints.maxWidth) {
          return full;
        }
        return Semantics(
          label: display,
          excludeSemantics: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  name.substring(0, split),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
              Text(ending, style: style, maxLines: 1),
            ],
          ),
        );
      },
    );
  }
}
