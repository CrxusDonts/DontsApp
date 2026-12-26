// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'da_motion.dart';
import 'da_overlay.dart';
import 'da_shad_theme.dart';
import 'da_tokens.dart';

/// Visual trigger surface for [DaSelect].
enum DaSelectVariant {
  /// Standard Native form field capsule (`glassSolid` + `0.5px hairline`).
  field,

  /// Floating frosted filter pill (`glass` + `0.5px rimFlat` + `shadowGlass`).
  glass,

  /// Compact recessed inline filter pill (`well` fill, borderless at rest).
  well,
}

/// Option descriptor for [DaSelect].
@immutable
class DaSelectOption<T> {
  const DaSelectOption({required this.value, required this.label, this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

/// Unified Stringers Native dropdown/select replacing raw Material
/// `DropdownButton` and `DropdownButtonFormField`.
///
/// Renders a Native capsule trigger (`9999px`) and a WebView-safe `26px`
/// `readingSurfaceSolid` floating menu panel with `0.5px` top-lit rim,
/// `8px` `well` hover pills, and an `amber` active checkmark (zero
/// `BackdropFilter` so it remains crisp over embedded `EditorView`s).
class DaSelect<T> extends StatefulWidget {
  const DaSelect({
    super.key,
    required this.options,
    required this.onChanged,
    this.value,
    this.label,
    this.placeholder,
    this.leadingIcon,
    this.enabled = true,
    this.expanded = true,
    this.minWidth,
    this.maxWidth,
    this.maxHeight,
    this.variant = DaSelectVariant.field,
    this.semanticLabel,
    this.searchPlaceholder,
  });

  final T? value;
  final List<DaSelectOption<T>> options;
  final ValueChanged<T?>? onChanged;
  final String? label;
  final String? placeholder;
  final IconData? leadingIcon;
  final bool enabled;
  final bool expanded;
  final double? minWidth;
  final double? maxWidth;
  final double? maxHeight;
  final DaSelectVariant variant;
  final String? semanticLabel;
  final String? searchPlaceholder;

  @override
  State<DaSelect<T>> createState() => _DaSelectState<T>();
}

class _DaSelectState<T> extends State<DaSelect<T>> {
  late final ShadSelectController<T> _controller;
  late final ShadPopoverController _popoverController;

  final _search = TextEditingController();
  final _activeRow = GlobalKey();
  final _selectKey = GlobalKey<ShadSelectState<T>>();
  late final _searchFocus = FocusNode(onKeyEvent: _key);
  int _index = 0;
  List<DaSelectOption<T>> get _matches {
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return widget.options;
    return widget.options
        .where((item) => item.label.toLowerCase().contains(query))
        .toList();
  }

  void _choose() {
    final matches = _matches;
    if (_index < matches.length) {
      _selectKey.currentState?.select(matches[_index].value);
    }
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !_search.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _popoverController.hide();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _choose();
      return KeyEventResult.handled;
    }
    final options = _matches;
    if (options.isEmpty) return KeyEventResult.ignored;
    final next = switch (key) {
      LogicalKeyboardKey.arrowDown => (_index + 1) % options.length,
      LogicalKeyboardKey.arrowUp => (_index - 1) % options.length,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => options.length - 1,
      _ => null,
    };
    if (next == null) return KeyEventResult.ignored;
    setState(() => _index = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _activeRow.currentContext;
      if (row != null) Scrollable.ensureVisible(row, alignment: .5);
    });
    return KeyEventResult.handled;
  }

  bool get _hasSelectedOption =>
      widget.value != null &&
      widget.options.any((option) => option.value == widget.value);

  Set<T> get _resolvedSelection =>
      _hasSelectedOption ? <T>{widget.value as T} : <T>{};

  @override
  void initState() {
    super.initState();
    _controller = ShadSelectController<T>(initialValue: _resolvedSelection);
    _popoverController = ShadPopoverController();
  }

  @override
  void didUpdateWidget(covariant DaSelect<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _resolvedSelection;
    final current = _controller.value;
    if (current.length != next.length || !current.containsAll(next)) {
      _controller.value = next;
    }
    if (!widget.enabled && oldWidget.enabled) {
      hideShadPopoverSafely(_popoverController, isMounted: () => mounted);
    }
  }

  @override
  void deactivate() {
    hideShadPopoverSafely(_popoverController, isMounted: () => mounted);
    super.deactivate();
  }

  @override
  void dispose() {
    _searchFocus.dispose();
    _search.dispose();
    _controller.dispose();
    _popoverController.dispose();
    super.dispose();
  }

  String _labelFor(T value) {
    for (final option in widget.options) {
      if (option.value == value) return option.label;
    }
    return '$value';
  }

  IconData? _iconFor(T value) {
    for (final option in widget.options) {
      if (option.value == value) return option.icon;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final interactive =
        widget.enabled && widget.onChanged != null && widget.options.isNotEmpty;
    final compact = widget.variant != DaSelectVariant.field;
    final triggerFill = switch (widget.variant) {
      DaSelectVariant.field => da.glassSolid,
      DaSelectVariant.glass => da.glass,
      DaSelectVariant.well => da.well,
    };
    final triggerBorder = switch (widget.variant) {
      DaSelectVariant.field => ShadBorder.all(
        width: 0.5,
        color: da.hairline,
        radius: da.borderRadiusFull,
      ),
      DaSelectVariant.glass => ShadBorder.all(
        width: 0.5,
        color: da.rimFlat,
        radius: da.borderRadiusFull,
      ),
      DaSelectVariant.well => ShadBorder.all(
        width: 0.5,
        color: Colors.transparent,
        radius: da.borderRadiusFull,
      ),
    };
    final triggerShadows = widget.variant == DaSelectVariant.well
        ? const <BoxShadow>[]
        : da.shadowGlass;

    final triggerTextStyle = da.uiTextStyle(
      fontSize: compact ? 12.5 : 13.5,
      fontWeight: FontWeight.w400,
      height: 1.3,
      color: interactive ? da.ink : da.ink3,
    );
    final placeholderStyle = da.uiTextStyle(
      fontSize: compact ? 12.5 : 13.5,
      fontWeight: FontWeight.w400,
      height: 1.3,
      color: da.ink3,
    );

    final decoration = ShadDecoration(
      color: triggerFill,
      shadows: triggerShadows,
      border: triggerBorder,
      focusedBorder: ShadBorder.all(
        width: 1,
        color: da.amber,
        radius: da.borderRadiusFull,
      ),
      secondaryFocusedBorder: ShadBorder.all(
        width: 2,
        color: da.ring,
        radius: da.borderRadiusFull,
        offset: 1,
      ),
    );

    final select = ensureDaShadTheme(
      context,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final useFullWidth = widget.expanded && constraints.hasBoundedWidth;
          final effectiveMinWidth = useFullWidth
              ? constraints.maxWidth
              : (widget.minWidth ?? (compact ? 88.0 : 128.0));
          final effectiveMaxWidth = useFullWidth
              ? constraints.maxWidth
              : (widget.maxWidth ?? double.infinity);

          final searchable = widget.searchPlaceholder != null;
          final matches = searchable ? _matches : widget.options;
          final widgetSelect = ShadSelect<T>.raw(
            key: searchable ? _selectKey : null,
            variant: searchable
                ? ShadSelectVariant.search
                : ShadSelectVariant.primary,
            searchFocusNode: searchable ? _searchFocus : null,
            onSearchChanged: searchable
                ? (value) {
                    if (value.isEmpty && mounted) {
                      _search.clear();
                      setState(() => _index = 0);
                    }
                  }
                : null,
            search: searchable
                ? TextField(
                    controller: _search,
                    focusNode: _searchFocus,
                    decoration: InputDecoration(
                      hintText: widget.searchPlaceholder,
                      prefixIcon: const Icon(LucideIcons.search, size: 16),
                    ),
                    onChanged: (_) => setState(() => _index = 0),
                    onSubmitted: (_) => _choose(),
                  )
                : null,

            controller: _controller,
            popoverController: _popoverController,
            enabled: interactive,
            effects: DaMotion.popoverEffectsOf(context),
            popoverReverseDuration: DaMotion.fadeFastOf(context),
            minWidth: effectiveMinWidth,
            maxWidth: effectiveMaxWidth,
            maxHeight: widget.maxHeight ?? 340,
            decoration: decoration,
            padding: compact
                ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
                : const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            optionsPadding: const EdgeInsets.all(8),
            placeholderStyle: placeholderStyle,
            placeholder: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (widget.leadingIcon != null) ...<Widget>[
                  Icon(widget.leadingIcon, size: 13.5, color: da.ink2),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    widget.placeholder ?? '请选择',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: placeholderStyle,
                  ),
                ),
              ],
            ),
            trailing: Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Icon(
                compact ? LucideIcons.chevronsUpDown : LucideIcons.chevronDown,
                size: compact ? 12.5 : 15,
                color: interactive ? da.ink3 : da.ink3.withValues(alpha: 0.6),
              ),
            ),
            onChanged: interactive ? widget.onChanged : null,
            selectedOptionBuilder: (context, value) {
              final icon = _iconFor(value) ?? widget.leadingIcon;
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(
                      icon,
                      size: compact ? 13 : 15,
                      color: interactive ? da.ink2 : da.ink3,
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      _labelFor(value),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: triggerTextStyle,
                    ),
                  ),
                ],
              );
            },
            options: <Widget>[
              if (matches.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('没有匹配的选项'),
                ),
              for (final (index, option) in matches.indexed)
                ShadOption<T>(
                  key: searchable && index == _index ? _activeRow : null,

                  value: option.value,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (option.icon != null) ...<Widget>[
                        Icon(option.icon, size: 15, color: da.ink2),
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: Text(
                          option.label,
                          style: searchable && index == _index
                              ? da.uiTextStyle(color: da.amber)
                              : null,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );

          if (useFullWidth) {
            return SizedBox(width: constraints.maxWidth, child: widgetSelect);
          }
          return widgetSelect;
        },
      ),
    );

    final body = widget.label == null
        ? select
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: interactive ? _popoverController.toggle : null,
                child: Padding(
                  padding: const EdgeInsets.only(left: 2, bottom: 5),
                  child: Text(
                    widget.label!,
                    style: da.uiTextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: da.ink2,
                    ),
                  ),
                ),
              ),
              select,
            ],
          );

    return Semantics(label: widget.semanticLabel ?? widget.label, child: body);
  }
}

/// Builds a Native-styled [PopupMenuItem] preserving exact `PopupMenuItem<T>`
/// runtime type while rendering an `8px` `well` / `dangerTint` hover pill,
/// bare `16px` leading glyph in `ink2` / `danger`, and optional `amber`
/// trailing checkmark.
PopupMenuItem<T> daPopupMenuItem<T>(
  BuildContext context, {
  Key? key,
  required T value,
  required String label,
  IconData? icon,
  Widget? trailing,
  bool enabled = true,
  bool selected = false,
  bool destructive = false,
  double height = 36,
  int maxLines = 1,
}) {
  return PopupMenuItem<T>(
    key: key,
    value: value,
    enabled: enabled,
    height: height,
    padding: EdgeInsets.zero,
    child: _DaMenuRowContent(
      label: label,
      icon: icon,
      trailing: trailing,
      enabled: enabled,
      selected: selected,
      destructive: destructive,
      minHeight: height,
      maxLines: maxLines,
    ),
  );
}

/// Non-interactive Native section header row inside a `PopupMenuButton` or
/// `showMenu` list.
PopupMenuItem<T> daPopupMenuHeader<T>(
  BuildContext context,
  String label, {
  double height = 28,
}) {
  final da = context.da;
  return PopupMenuItem<T>(
    enabled: false,
    height: height,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: da.uiTextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: da.ink2,
      ),
    ),
  );
}

/// Hairline `0.5px` Native divider inside a popup menu.
PopupMenuDivider daPopupMenuDivider(BuildContext context) {
  return PopupMenuDivider(
    height: 9,
    thickness: 0.5,
    indent: 8,
    endIndent: 8,
    color: context.da.hairline,
  );
}

class _DaMenuRowContent extends StatefulWidget {
  const _DaMenuRowContent({
    required this.label,
    required this.enabled,
    required this.selected,
    required this.destructive,
    required this.minHeight,
    required this.maxLines,
    this.icon,
    this.trailing,
  });

  final String label;
  final IconData? icon;
  final Widget? trailing;
  final bool enabled;
  final bool selected;
  final bool destructive;
  final double minHeight;
  final int maxLines;

  @override
  State<_DaMenuRowContent> createState() => _DaMenuRowContentState();
}

class _DaMenuRowContentState extends State<_DaMenuRowContent> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final fg = !widget.enabled
        ? da.ink3
        : widget.destructive
        ? da.danger
        : da.ink;
    final iconColor = !widget.enabled
        ? da.ink3
        : widget.destructive
        ? da.danger
        : widget.selected
        ? da.amber
        : da.ink2;
    final bg = !widget.enabled
        ? Colors.transparent
        : _hovered
        ? (widget.destructive ? da.dangerTint : da.well)
        : widget.selected
        ? da.well.withValues(alpha: 0.55)
        : Colors.transparent;

    return MouseRegion(
      onEnter: widget.enabled ? (_) => setState(() => _hovered = true) : null,
      onExit: widget.enabled ? (_) => setState(() => _hovered = false) : null,
      child: DaAnimatedSurface(
        duration: DaMotion.fadeFastOf(context),
        curve: DaMotion.snappyCurve,
        constraints: BoxConstraints(minHeight: widget.minHeight),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: da.borderRadiusRibbon,
        ),
        child: Row(
          children: <Widget>[
            if (widget.icon != null) ...<Widget>[
              Icon(widget.icon, size: 16, color: iconColor),
              const SizedBox(width: 9),
            ],
            Flexible(
              child: Text(
                widget.label,
                maxLines: widget.maxLines,
                overflow: TextOverflow.ellipsis,
                style: da.uiTextStyle(
                  fontSize: 13.5,
                  fontWeight: widget.selected
                      ? FontWeight.w600
                      : FontWeight.w400,
                  height: 1.3,
                  color: fg,
                ),
              ),
            ),
            if (widget.trailing != null) ...<Widget>[
              const SizedBox(width: 10),
              widget.trailing!,
            ],
            if (widget.selected) ...<Widget>[
              const SizedBox(width: 10),
              Icon(LucideIcons.check, size: 15, color: da.amber),
            ],
          ],
        ),
      ),
    );
  }
}
