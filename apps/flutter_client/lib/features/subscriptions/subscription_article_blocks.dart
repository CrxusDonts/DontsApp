// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import '../../ui/core/ui_core.dart';

/// Fenced code block for subscription articles with `val_highlight` and copy toast.
class SubscriptionCodeBlock extends StatelessWidget {
  const SubscriptionCodeBlock({
    super.key,
    required this.language,
    required this.code,
  });

  final String language;
  final String code;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return DaCodeBlock(
      language: language,
      code: code,
      codeTextStyle: da.monoTextStyle(
        fontSize: 13,
        height: 1.6,
        color: da.codeFg,
      ),
      copyFeedback: DaCodeBlockCopyFeedback.toast,
    );
  }
}

/// Hairline-bordered rounded markdown table for subscription articles.
class SubscriptionMarkdownTable extends StatelessWidget {
  const SubscriptionMarkdownTable({
    super.key,
    required this.rows,
    required this.textStyle,
    required this.config,
  });

  final List<CustomTableRow> rows;
  final TextStyle textStyle;
  final GptMarkdownConfig config;

  @override
  Widget build(BuildContext context) {
    final cellStyle = textStyle.copyWith(
      fontSize: (textStyle.fontSize ?? 16) - 1.5,
      height: 1.55,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    return DaMarkdownTable(
      rows: rows,
      textStyle: textStyle,
      config: config,
      margin: const EdgeInsets.symmetric(vertical: 12),
      cellTextStyle: cellStyle,
      html: false,
    );
  }
}

/// 160ms directional fade-and-slide transition for J/K article navigation.
class SubscriptionArticleTransition extends StatefulWidget {
  const SubscriptionArticleTransition({
    super.key,
    required this.id,
    required this.index,
    required this.child,
  });

  final String? id;
  final int index;
  final Widget child;

  @override
  State<SubscriptionArticleTransition> createState() =>
      _SubscriptionArticleTransitionState();
}

class _SubscriptionArticleTransitionState
    extends State<SubscriptionArticleTransition>
    with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(
    vsync: this,
    duration: DaMotion.crossFade,
    value: 1,
  );
  late final _progress = _turn.drive(CurveTween(curve: DaMotion.curve));
  bool _backwards = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (DaMotion.isReduced(context)) _turn.value = 1;
  }

  @override
  void didUpdateWidget(covariant SubscriptionArticleTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.id == oldWidget.id) return;
    if (widget.id == null || oldWidget.id == null) {
      _turn.value = 1;
      return;
    }
    if (_turn.isAnimating) return;
    _backwards =
        widget.index >= 0 &&
        oldWidget.index >= 0 &&
        widget.index < oldWidget.index;
    if (DaMotion.isReduced(context)) {
      _turn.value = 1;
    } else {
      _turn.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyed = KeyedSubtree(key: ValueKey(widget.id), child: widget.child);
    if (_turn.isCompleted) return keyed;
    return ClipRect(
      child: FadeTransition(
        opacity: _progress.drive(Tween<double>(begin: 0.68, end: 1)),
        child: SlideTransition(
          position: _progress.drive(
            Tween(
              begin: Offset(_backwards ? -0.02 : 0.02, 0),
              end: Offset.zero,
            ),
          ),
          child: keyed,
        ),
      ),
    );
  }
}
