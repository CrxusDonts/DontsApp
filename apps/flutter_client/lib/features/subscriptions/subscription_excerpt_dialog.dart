part of 'subscription_dialogs.dart';

Future<String?> promptSubscriptionExcerpt(
  BuildContext context,
  String markdown,
) => _subscriptionOverlay<String>(
  context,
  builder: (_) => _Excerpt(markdown: markdown),
);

class _Excerpt extends StatefulWidget {
  const _Excerpt({required this.markdown});
  final String markdown;

  @override
  State<_Excerpt> createState() => _ExcerptState();
}

class _ExcerptState extends State<_Excerpt> {
  final _editor = TextEditingController();
  late final _paragraphs = splitSubscriptionMarkdownParagraphs(widget.markdown);
  bool _paragraphMode = false;
  int? _rangeStart;
  int? _rangeEnd;
  String? _error;
  String _raw = '';
  final _scroll = ScrollController();
  final _focus = FocusNode();
  int _cursor = 0;
  static const _extent = 78.0;

  void _changeMode(bool paragraphs) {
    setState(() {
      _error = null;
      if (!_paragraphMode) _raw = _editor.text;
      _paragraphMode = paragraphs;
      if (paragraphs) {
        _syncParagraphText();
      } else {
        _editor.text = _raw;
      }
    });
  }

  KeyEventResult _navigate(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent) _toggleParagraph(_cursor);
      return KeyEventResult.handled;
    }
    final next = switch (key) {
      LogicalKeyboardKey.arrowDown => _cursor + 1,
      LogicalKeyboardKey.arrowUp => _cursor - 1,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => _paragraphs.length - 1,
      _ => null,
    };
    if (next == null) return KeyEventResult.ignored;
    setState(() => _cursor = next.clamp(0, _paragraphs.length - 1));
    _reveal();
    return KeyEventResult.handled;
  }

  void _reveal() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    final top = _cursor * _extent;
    if (top < pos.pixels ||
        top + _extent > pos.pixels + pos.viewportDimension) {
      _scroll.jumpTo(
        (top - (pos.viewportDimension - _extent) / 2).clamp(
          0.0,
          pos.maxScrollExtent,
        ),
      );
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _focus.dispose();
    _editor.dispose();
    super.dispose();
  }

  void _toggleParagraph(int index) {
    setState(() {
      _error = null;
      if (_rangeStart == null) {
        _rangeStart = index;
        _rangeEnd = index;
      } else if (_rangeStart == index &&
          (_rangeEnd == null || _rangeEnd == index)) {
        _rangeStart = null;
        _rangeEnd = null;
      } else if (_rangeEnd == null || _rangeStart == _rangeEnd) {
        _rangeEnd = index;
      } else {
        _rangeStart = index;
        _rangeEnd = index;
      }
      _syncParagraphText();
    });
  }

  void _syncParagraphText() {
    final start = _rangeStart;
    if (start == null) {
      _editor.clear();
      return;
    }
    final s = start < (_rangeEnd ?? start) ? start : (_rangeEnd ?? start);
    final e = start > (_rangeEnd ?? start) ? start : (_rangeEnd ?? start);
    _editor.text = widget.markdown.substring(
      _paragraphs[s].start,
      _paragraphs[e].end,
    );
  }

  void _submitLeading() {
    final leading = leadingSubscriptionExcerpt(widget.markdown);
    if (leading.isNotEmpty) Navigator.pop(context, leading);
  }

  void _submit() {
    final text = _editor.text;
    if (text.trim().isEmpty ||
        text.runes.length > 20000 ||
        !widget.markdown.contains(text)) {
      setState(() => _error = '请选择正文中连续的原文，最多 20,000 个字符。');
      return;
    }
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final startIdx = _rangeStart == null
        ? -1
        : (_rangeStart! < (_rangeEnd ?? _rangeStart!)
              ? _rangeStart!
              : (_rangeEnd ?? _rangeStart!));
    final endIdx = _rangeStart == null
        ? -1
        : (_rangeStart! > (_rangeEnd ?? _rangeStart!)
              ? _rangeStart!
              : (_rangeEnd ?? _rangeStart!));
    final currentRunes = _editor.text.runes.length;
    return _OverlayBody(
      title: '选择摘录',
      children: [
        Text(
          '文章超过收集箱长度限制，可按段落点选、截取开头或从下方选取连续片段。',
          style: da.uiTextStyle(fontSize: 13.5, color: da.ink2),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (_paragraphs.length > 1)
              DaSegmentedControl<bool>(
                semanticLabel: '摘录方式',
                compact: true,
                value: _paragraphMode,
                onChanged: _changeMode,
                options: const [
                  DaSegmentedOption(value: true, label: '按段落选择'),
                  DaSegmentedOption(value: false, label: '精细文本选择'),
                ],
              ),
            ShadButton.secondary(
              size: ShadButtonSize.sm,
              leading: const Icon(LucideIcons.scissors, size: 14),
              onPressed: _submitLeading,
              child: const Text('直接存入开头摘录'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_paragraphMode)
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: da.well,
              borderRadius: da.borderRadiusRibbon,
            ),
            constraints: const BoxConstraints(maxHeight: 260),
            child: Focus(
              focusNode: _focus,
              onKeyEvent: _navigate,
              onFocusChange: (focused) {
                if (mounted) setState(() {});
                if (focused) _reveal();
              },
              child: ExcludeFocus(
                child: ListView.builder(
                  controller: _scroll,
                  itemExtent: _extent,

                  shrinkWrap: true,
                  itemCount: _paragraphs.length,
                  itemBuilder: (context, index) {
                    final slice = _paragraphs[index];
                    final selected =
                        startIdx >= 0 && index >= startIdx && index <= endIdx;
                    final highlighted = _focus.hasFocus && _cursor == index;
                    final prefix = startIdx == endIdx
                        ? ''
                        : index == startIdx
                        ? '【起】'
                        : index == endIdx
                        ? '【止】'
                        : '';
                    return Semantics(
                      selected: selected,
                      liveRegion: highlighted,
                      focused: highlighted,
                      child: InkWell(
                        borderRadius: da.borderRadiusRibbon,
                        onTap: () {
                          _cursor = index;
                          _focus.requestFocus();
                          _toggleParagraph(index);
                        },
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 2),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? da.accentFg.withValues(alpha: 0.14)
                                : Colors.transparent,
                            borderRadius: da.borderRadiusRibbon,
                            border: Border.all(
                              color: highlighted
                                  ? da.accentFg
                                  : selected
                                  ? da.accentFg.withValues(alpha: 0.55)
                                  : Colors.transparent,
                              width: highlighted ? 2 : 0.8,
                            ),
                          ),
                          child: Text(
                            '$prefix${slice.preview}',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: da.uiTextStyle(
                              fontSize: 12.5,
                              color: selected ? da.ink : da.ink2,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          )
        else
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: da.well,
              borderRadius: da.borderRadiusRibbon,
            ),
            constraints: const BoxConstraints(maxHeight: 220),
            child: SingleChildScrollView(
              child: SelectableText(
                widget.markdown,
                onSelectionChanged: (selection, _) {
                  if (selection.isValid && !selection.isCollapsed) {
                    setState(() {
                      _error = null;
                      _editor.text = selection.textInside(widget.markdown);
                    });
                  }
                },
              ),
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Text(
                '要存入的原文摘录',
                style: da.uiTextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: da.ink2,
                ),
              ),
            ),
            Text(
              '$currentRunes / 20,000',
              style: da.tabularTextStyle(
                fontSize: 12,
                color: currentRunes > 20000 ? da.danger : da.ink2,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ShadInput(
          decoration: ShadTheme.of(context).textareaTheme.decoration,
          controller: _editor,
          readOnly: _paragraphMode,
          onChanged: (_) => setState(() => _error = null),
          minLines: 2,
          maxLines: 4,
          placeholder: const Text('从上方正文选择连续的一段原文'),
        ),
        if (_error case final error?) ...[
          const SizedBox(height: 6),
          Text(error, style: da.uiTextStyle(fontSize: 12.5, color: da.danger)),
        ],
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _submit,
          style: _primaryGlowStyle(da),
          child: const Text('存入摘录'),
        ),
      ],
    );
  }
}
