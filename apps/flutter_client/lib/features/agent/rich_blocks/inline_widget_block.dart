import 'dart:async';

// Shares Flutter Material primitives with workspace widgets.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../../platform/html_runtime_preview.dart';
import '../../../ui/core/ui_core.dart';

const String _defaultWidgetFontSans =
    "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Noto Sans SC', sans-serif";
const String _defaultWidgetFontMono =
    "'JetBrains Mono', 'SF Mono', Menlo, Monaco, Consolas, monospace";

String _cssColor(Color color) {
  final r = (color.r * 255).round().clamp(0, 255);
  final g = (color.g * 255).round().clamp(0, 255);
  final b = (color.b * 255).round().clamp(0, 255);
  if (color.a >= 0.999) {
    return '#${r.toRadixString(16).padLeft(2, '0')}'
        '${g.toRadixString(16).padLeft(2, '0')}'
        '${b.toRadixString(16).padLeft(2, '0')}';
  }
  return 'rgba($r, $g, $b, ${color.a.toStringAsFixed(3)})';
}

/// Derives DontsApp semantic CSS custom properties from [DaTokens] for inline
/// `dontsapp-widget` HTML runtimes.
Map<String, String> daWidgetCssVars(DaTokens da) => <String, String>{
  '--da-bg': _cssColor(da.canvas),
  '--da-surface': _cssColor(da.readingSurfaceSolid),
  '--da-border': _cssColor(da.hairline),
  '--da-fg': _cssColor(da.fg),
  '--da-muted': _cssColor(da.fgMuted),
  '--da-accent': _cssColor(da.accent),
  '--da-accent-fg': _cssColor(da.accentFg),
  '--da-success': _cssColor(da.success),
  '--da-warning': _cssColor(da.warning),
  '--da-danger': _cssColor(da.danger),
  '--da-font-sans': _defaultWidgetFontSans,
  '--da-font-mono': _defaultWidgetFontMono,
};

final RegExp _fullHtmlDocPattern = RegExp(
  r'<!doctype\b|<html\b',
  caseSensitive: false,
);
final RegExp _headOpenTagPattern = RegExp(
  r'<head\b[^>]*>',
  caseSensitive: false,
);
final RegExp _htmlOpenTagPattern = RegExp(
  r'<html\b([^>]*)>',
  caseSensitive: false,
);
final RegExp _dataThemeAttrPattern = RegExp(
  r'\bdata-theme\s*=',
  caseSensitive: false,
);

/// Wraps an HTML fragment (or augments a full HTML document) with DontsApp's
/// semantic `--da-*` CSS variables and flush transparent body defaults.
String buildThemedWidgetHtml(
  String rawSource, {
  required bool isDark,
  required Map<String, String> cssVars,
}) {
  final theme = isDark ? 'dark' : 'light';
  final varLines = <String>[
    'color-scheme: $theme;',
    for (final entry in cssVars.entries) '${entry.key}: ${entry.value};',
  ].join('\n  ');
  final styleTag =
      '<style data-dontsapp-theme>\n'
      ':root, [data-theme="$theme"] {\n'
      '  $varLines\n'
      '}\n'
      '*, *::before, *::after { box-sizing: border-box; }\n'
      'html, body {\n'
      '  margin: 0;\n'
      '  padding: 0;\n'
      '  background: transparent;\n'
      '  color: var(--da-fg);\n'
      '  font-family: var(--da-font-sans);\n'
      '  font-size: 14px;\n'
      '  box-sizing: border-box;\n'
      '}\n'
      '</style>';

  if (!_fullHtmlDocPattern.hasMatch(rawSource)) {
    return '<!doctype html>\n'
        '<html data-theme="$theme">\n'
        '<head>\n'
        '<meta charset="utf-8">\n'
        '<meta name="viewport" content="width=device-width, initial-scale=1">\n'
        '$styleTag\n'
        '</head>\n'
        '<body>\n'
        '$rawSource\n'
        '</body>\n'
        '</html>';
  }

  var html = rawSource;
  html = html.replaceFirstMapped(_htmlOpenTagPattern, (match) {
    final attrs = match.group(1) ?? '';
    if (_dataThemeAttrPattern.hasMatch(attrs)) {
      return match.group(0)!;
    }
    return '<html$attrs data-theme="$theme">';
  });

  if (_headOpenTagPattern.hasMatch(html)) {
    return html.replaceFirstMapped(
      _headOpenTagPattern,
      (match) => '${match.group(0)}\n$styleTag',
    );
  }
  if (_htmlOpenTagPattern.hasMatch(html)) {
    return html.replaceFirstMapped(
      _htmlOpenTagPattern,
      (match) =>
          '${match.group(0)}\n<head><meta charset="utf-8">\n$styleTag\n</head>',
    );
  }
  return '$styleTag\n$html';
}

/// Inline sandboxed `dontsapp-widget` card matching [AgentRichCodeBlock] chrome.
///
/// While [isStreaming] is `true`, [HtmlRuntimePreview] is never instantiated;
/// a quiet placeholder is displayed instead (with optional source inspection).
class AgentInlineWidgetBlock extends StatefulWidget {
  const AgentInlineWidgetBlock({
    super.key,
    required this.code,
    required this.isStreaming,
  });

  final String code;
  final bool isStreaming;

  @override
  State<AgentInlineWidgetBlock> createState() => _AgentInlineWidgetBlockState();
}

class _AgentInlineWidgetBlockState extends State<AgentInlineWidgetBlock> {
  bool _showSource = false;
  bool _copied = false;
  Timer? _copiedResetTimer;

  @override
  void dispose() {
    _copiedResetTimer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.code));
      if (!mounted) return;
      _copiedResetTimer?.cancel();
      setState(() => _copied = true);
      _copiedResetTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _copied = false);
      });
    } on PlatformException {
      // Clipboard errors stay silent inside passive widget cards.
    }
  }

  void _openFullscreen(BuildContext context, String themedHtml) {
    showDaDialog<void>(
      context: context,
      containsPlatformView: true,
      builder: (dialogContext) {
        final da = dialogContext.da;
        final previewHeight = MediaQuery.sizeOf(dialogContext).height * 0.72;
        return Dialog(
          backgroundColor: da.readingSurfaceSolid,
          insetPadding: const EdgeInsets.all(20),
          shape: RoundedRectangleBorder(
            borderRadius: da.borderRadiusHeroPanel,
            side: BorderSide(color: da.hairline, width: 0.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: double.infinity,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: da.well.withValues(alpha: 0.55),
                    border: Border(
                      bottom: BorderSide(color: da.hairline, width: 0.5),
                    ),
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(LucideIcons.blocks, size: 15, color: da.amber),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '自定义演示',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: da.uiTextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: da.ink,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        child: Text(
                          '完成',
                          style: da.uiTextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: da.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                HtmlRuntimePreview(
                  html: themedHtml,
                  externalResources: false,
                  height: previewHeight,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final isDark = da.brightness == Brightness.dark;
    final maxHeight = MediaQuery.sizeOf(context).width < 640 ? 450.0 : 760.0;
    final themedHtml = widget.isStreaming
        ? null
        : buildThemedWidgetHtml(
            widget.code,
            isDark: isDark,
            cssVars: daWidgetCssVars(da),
          );

    return Container(
      key: const ValueKey('agent-inline-widget-block'),
      margin: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: da.readingSurfaceSolid,
        borderRadius: da.borderRadiusTile,
        border: Border.all(color: da.hairline, width: 0.5),
        boxShadow: da.shadowGlass,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: da.well.withValues(alpha: 0.55),
              border: Border(
                bottom: BorderSide(color: da.hairline, width: 0.5),
              ),
            ),
            child: Row(
              children: <Widget>[
                Icon(LucideIcons.blocks, size: 13.5, color: da.fgFaint),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '自定义演示',
                    overflow: TextOverflow.ellipsis,
                    style: da.monoTextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: da.fgMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _WidgetHeaderButton(
                  icon: _showSource ? LucideIcons.eye : LucideIcons.code2,
                  label: _showSource ? '预览' : '源码',
                  active: _showSource,
                  onTap: () => setState(() => _showSource = !_showSource),
                ),
                if (themedHtml != null) ...<Widget>[
                  const SizedBox(width: 4),
                  _WidgetHeaderButton(
                    icon: LucideIcons.maximize2,
                    label: '全屏',
                    onTap: () => _openFullscreen(context, themedHtml),
                  ),
                ],
                if (_showSource) ...[
                  const SizedBox(width: 4),
                  _WidgetHeaderButton(
                    icon: _copied ? LucideIcons.check : LucideIcons.copy,
                    label: _copied ? '已复制' : '复制',
                    success: _copied,
                    onTap: _copy,
                  ),
                ],
              ],
            ),
          ),
          if (_showSource)
            Container(
              color: da.codeBg,
              padding: const EdgeInsets.all(14),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SelectableText(
                  widget.code,
                  style: da.monoTextStyle(
                    fontSize: 13,
                    height: 1.68,
                    color: da.codeFg,
                  ),
                ),
              ),
            )
          else if (widget.isStreaming)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: da.well.withValues(alpha: 0.6),
                  borderRadius: da.borderRadiusRibbon,
                  border: Border.all(color: da.hairline, width: 0.5),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    DaSpinner(color: da.amber),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '正在生成自定义演示…',
                        style: da.uiTextStyle(
                          fontSize: 12.5,
                          color: da.fgMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            HtmlRuntimePreview(
              html: themedHtml!,
              externalResources: false,
              autoHeight: true,
              height: 320,
              minHeight: 140,
              maxHeight: maxHeight,
            ),
        ],
      ),
    );
  }
}

class _WidgetHeaderButton extends StatefulWidget {
  const _WidgetHeaderButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.success = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool success;

  @override
  State<_WidgetHeaderButton> createState() => _WidgetHeaderButtonState();
}

class _WidgetHeaderButtonState extends State<_WidgetHeaderButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final bg = widget.success
        ? da.successTint
        : widget.active
        ? da.well
        : (_hovered ? da.hover : Colors.transparent);
    final fg = widget.success
        ? da.success
        : widget.active
        ? da.amber
        : (_hovered ? da.fg : da.fgMuted);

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
            borderRadius: da.borderRadiusFull,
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
