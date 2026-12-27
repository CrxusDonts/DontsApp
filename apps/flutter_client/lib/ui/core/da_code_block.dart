import 'dart:async';

// Shares Flutter Material primitives with workspace code blocks.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:val_highlight/val_highlight.dart' show HighlightResult;

import 'da_status.dart';
import 'da_syntax_highlight.dart';
import 'da_toast.dart';
import 'da_tokens.dart';

/// Built-in copy feedback behavior for [DaCodeBlock].
enum DaCodeBlockCopyFeedback {
  /// Copies to clipboard and flips the copy button to `已复制` for 2 seconds.
  inline,

  /// Copies to clipboard and displays `已复制代码` via [showDaToast].
  toast,
}

/// Shared fenced code block card with Native header bar, copy action, optional
/// header action pills, horizontal scroll or soft-wrap, and `val_highlight`
/// syntax highlighting.
class DaCodeBlock extends StatefulWidget {
  const DaCodeBlock({
    super.key,
    required this.language,
    required this.code,
    this.headerLabel,
    this.headerIcon,
    this.headerActions = const <Widget>[],
    this.customBody,
    this.highlightEnabled = true,
    this.jsonBackedLanguages = const <String>{},
    this.wrapped = false,
    this.selectable = false,
    this.isCodeSurface = true,
    this.bodySurfaceColor,
    this.borderColor,
    this.borderWidth = 0.5,
    this.borderRadius,
    this.boxShadow,
    this.margin = const EdgeInsets.symmetric(vertical: 8),
    this.headerPadding = const EdgeInsets.symmetric(
      horizontal: 12,
      vertical: 8,
    ),
    this.bodyPadding = const EdgeInsets.all(12),
    this.codeTextStyle,
    this.copyFeedback = DaCodeBlockCopyFeedback.toast,
    this.onCopy,
  });

  final String language;
  final String code;
  final String? headerLabel;
  final IconData? headerIcon;
  final List<Widget> headerActions;
  final Widget? customBody;
  final bool highlightEnabled;
  final Set<String> jsonBackedLanguages;
  final bool wrapped;
  final bool selectable;
  final bool isCodeSurface;
  final Color? bodySurfaceColor;
  final Color? borderColor;
  final double borderWidth;
  final BorderRadius? borderRadius;
  final List<BoxShadow>? boxShadow;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry headerPadding;
  final EdgeInsetsGeometry bodyPadding;
  final TextStyle? codeTextStyle;
  final DaCodeBlockCopyFeedback copyFeedback;
  final FutureOr<void> Function(String code)? onCopy;

  @override
  State<DaCodeBlock> createState() => _DaCodeBlockState();
}

class _DaCodeBlockState extends State<DaCodeBlock> {
  bool _copied = false;
  Timer? _copiedResetTimer;
  Future<DaSyntaxHighlight>? _highlight;
  HighlightResult? _cachedTokens;
  Color? _cachedCodeFg;
  Color? _cachedCodeKeyword;
  List<TextSpan>? _cachedSpans;

  @override
  void initState() {
    super.initState();
    _prepareHighlight();
  }

  @override
  void didUpdateWidget(covariant DaCodeBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.code != widget.code ||
        oldWidget.language != widget.language ||
        oldWidget.highlightEnabled != widget.highlightEnabled ||
        oldWidget.customBody != widget.customBody) {
      _prepareHighlight();
    }
  }

  @override
  void dispose() {
    _copiedResetTimer?.cancel();
    super.dispose();
  }

  void _prepareHighlight() {
    _cachedTokens = null;
    _cachedSpans = null;
    final shouldHighlight =
        widget.customBody == null &&
        widget.highlightEnabled &&
        widget.language.trim().isNotEmpty &&
        widget.code.isNotEmpty;
    _highlight = shouldHighlight
        ? daHighlightCode(
            widget.code,
            language: widget.language,
            jsonBackedLanguages: widget.jsonBackedLanguages,
          )
        : null;
  }

  List<TextSpan> _spansFor(HighlightResult result, DaTokens da) {
    if (identical(_cachedTokens, result) &&
        _cachedCodeFg == da.codeFg &&
        _cachedCodeKeyword == da.codeKeyword &&
        _cachedSpans != null) {
      return _cachedSpans!;
    }
    final spans = daBuildSyntaxSpans(
      widget.code,
      result,
      daCodeSyntaxTheme(da),
    );
    _cachedTokens = result;
    _cachedCodeFg = da.codeFg;
    _cachedCodeKeyword = da.codeKeyword;
    _cachedSpans = spans;
    return spans;
  }

  Future<void> _copy() async {
    if (widget.onCopy case final customCopy?) {
      await customCopy(widget.code);
      return;
    }
    try {
      await Clipboard.setData(ClipboardData(text: widget.code));
      if (!mounted) return;
      switch (widget.copyFeedback) {
        case DaCodeBlockCopyFeedback.inline:
          _copiedResetTimer?.cancel();
          setState(() => _copied = true);
          _copiedResetTimer = Timer(const Duration(seconds: 2), () {
            if (mounted) setState(() => _copied = false);
          });
        case DaCodeBlockCopyFeedback.toast:
          showDaToast(context, '已复制代码', tone: DaStatusTone.success);
      }
    } on PlatformException {
      if (!mounted) return;
      if (widget.copyFeedback == DaCodeBlockCopyFeedback.toast) {
        showDaToast(context, '无法写入剪贴板，请重试。', tone: DaStatusTone.warning);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final trimmedLanguage = widget.language.trim();
    final label =
        widget.headerLabel ??
        (trimmedLanguage.isEmpty ? 'text' : trimmedLanguage);
    final containerColor = widget.isCodeSurface
        ? da.codeBg
        : da.readingSurfaceSolid;
    final headerColor = widget.isCodeSurface
        ? da.codeHead
        : da.well.withValues(alpha: 0.55);
    final headerIconColor = widget.isCodeSurface ? da.codeMuted : da.fgFaint;
    final headerLabelColor = widget.isCodeSurface
        ? (widget.headerIcon == null ? da.codeMuted : da.codeFg)
        : da.fgMuted;

    return Container(
      margin: widget.margin,
      decoration: BoxDecoration(
        color: containerColor,
        borderRadius: widget.borderRadius ?? da.borderRadiusRibbon,
        border: Border.all(
          color: widget.borderColor ?? da.hairline,
          width: widget.borderWidth,
        ),
        boxShadow: widget.boxShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            padding: widget.headerPadding,
            decoration: BoxDecoration(
              color: headerColor,
              border: Border(
                bottom: BorderSide(color: da.hairline, width: 0.5),
              ),
            ),
            child: Row(
              children: <Widget>[
                if (widget.headerIcon case final icon?) ...<Widget>[
                  Icon(icon, size: 13.5, color: headerIconColor),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: da.monoTextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: headerLabelColor,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ...widget.headerActions,
                if (widget.headerActions.isNotEmpty) const SizedBox(width: 4),
                DaCodeBlockHeaderButton(
                  icon: _copied ? LucideIcons.check : LucideIcons.copy,
                  label: _copied ? '已复制' : '复制',
                  success: _copied,
                  codeSurface: widget.isCodeSurface,
                  onTap: _copy,
                ),
              ],
            ),
          ),
          if (widget.customBody case final body?)
            body
          else
            Container(
              color: widget.bodySurfaceColor,
              padding: widget.bodyPadding,
              child: _buildCodeBody(da),
            ),
        ],
      ),
    );
  }

  Widget _buildCodeBody(DaTokens da) {
    final style =
        widget.codeTextStyle ??
        da.monoTextStyle(fontSize: 13, height: 1.6, color: da.codeFg);

    Widget wrapScroller(Widget content) {
      if (widget.wrapped) return content;
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: content,
      );
    }

    Widget buildPlain() => widget.selectable
        ? SelectableText(widget.code, style: style)
        : Text(widget.code, style: style);

    if (_highlight == null) {
      return wrapScroller(buildPlain());
    }

    return FutureBuilder<DaSyntaxHighlight>(
      key: ObjectKey(_highlight),
      future: _highlight,
      builder: (context, snapshot) {
        final tokens = snapshot.data?.tokens;
        if (tokens == null) return wrapScroller(buildPlain());
        final span = TextSpan(style: style, children: _spansFor(tokens, da));
        return wrapScroller(
          widget.selectable ? SelectableText.rich(span) : Text.rich(span),
        );
      },
    );
  }
}

/// Interactive pill button used in [DaCodeBlock] headers (`自动换行`, `源码`, `复制`).
class DaCodeBlockHeaderButton extends StatefulWidget {
  const DaCodeBlockHeaderButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.success = false,
    this.codeSurface = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool success;
  final bool codeSurface;

  @override
  State<DaCodeBlockHeaderButton> createState() =>
      _DaCodeBlockHeaderButtonState();
}

class _DaCodeBlockHeaderButtonState extends State<DaCodeBlockHeaderButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final baseFg = widget.codeSurface ? da.codeMuted : da.fgMuted;
    final strongFg = widget.codeSurface ? da.codeFg : da.fg;
    final bg = widget.success
        ? da.successTint
        : widget.active
        ? (widget.codeSurface ? da.accentSoft : da.well)
        : (_hovered ? da.hover : Colors.transparent);
    final fg = widget.success
        ? da.success
        : widget.active
        ? (widget.codeSurface ? da.accentFg : da.accentFg)
        : (_hovered ? strongFg : baseFg);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: da.borderRadiusControl,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(widget.icon, size: 12.5, color: fg),
              const SizedBox(width: 4),
              Text(
                widget.label,
                style: da.uiTextStyle(
                  fontSize: 11.5,
                  fontWeight: widget.active || widget.success
                      ? FontWeight.w600
                      : FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
