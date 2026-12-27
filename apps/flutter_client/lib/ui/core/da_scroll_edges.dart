import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/widgets.dart';

import 'da_responsive.dart';
import 'da_tokens.dart';

/// Shows a boundary only where content continues beyond the viewport.
class DaScrollEdges extends StatefulWidget {
  const DaScrollEdges({
    super.key,
    required this.axis,
    required this.child,
    required this.builder,
  });

  final Axis axis;
  final Widget child;
  final Widget Function(bool before, bool after, Widget child) builder;

  @override
  State<DaScrollEdges> createState() => _DaScrollEdgesState();
}

class _DaScrollEdgesState extends State<DaScrollEdges> {
  (bool, bool) _edges = (false, false);

  bool _update(ScrollMetrics metrics, int depth) {
    if (depth != 0 || metrics.axis != widget.axis) return false;
    final before = metrics.extentBefore > 0;
    final after = metrics.extentAfter > 0;
    final next = axisDirectionIsReversed(metrics.axisDirection)
        ? (after, before)
        : (before, after);
    if (_edges != next) setState(() => _edges = next);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (event) => _update(event.metrics, event.depth),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (event) => _update(event.metrics, event.depth),
        child: widget.builder(_edges.$1, _edges.$2, widget.child),
      ),
    );
  }
}

/// Fades only the edges with hidden content, without replacing the scroll
/// view or its focus subtree when the window size changes.
class DaScrollFade extends StatelessWidget {
  static const verticalExtent = 14.0;

  const DaScrollFade({
    super.key,
    this.axis = Axis.vertical,
    required this.child,
  });

  final Axis axis;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const solid = Color(0xffffffff);
    const clear = Color(0x00ffffff);
    final horizontal = axis == Axis.horizontal;
    final highContrast = MediaQuery.highContrastOf(context);
    return DaScrollEdges(
      axis: axis,
      builder: (before, after, child) => ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) {
          final extent = horizontal ? rect.width : rect.height;
          final fade = ((horizontal ? 30 : verticalExtent) / extent).clamp(
            0.0,
            0.5,
          );
          return LinearGradient(
            begin: horizontal ? Alignment.centerLeft : Alignment.topCenter,
            end: horizontal ? Alignment.centerRight : Alignment.bottomCenter,
            stops: [0, fade, 1 - fade, 1],
            colors: [
              before && !highContrast ? clear : solid,
              solid,
              solid,
              after && !highContrast ? clear : solid,
            ],
          ).createShader(rect);
        },
        child: child,
      ),
      child: child,
    );
  }
}

/// Keep the form scrollable between an AlertDialog's title and actions.
/// The viewport has enough room for focus rings at both ends of the form.
class DaDialogScrollBody extends StatelessWidget {
  const DaDialogScrollBody({super.key, required this.child});

  static const insets = EdgeInsets.fromLTRB(20, 10, 20, 10);
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final edge = BorderSide(color: context.da.hairline, width: 0.5);
    return DaScrollEdges(
      axis: Axis.vertical,
      builder: (top, bottom, child) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border(
            top: top ? edge : BorderSide.none,
            bottom: bottom ? edge : BorderSide.none,
          ),
        ),
        child: child,
      ),
      child: DaFormScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        child: child,
      ),
    );
  }
}

/// Show the focused control and its ring on traversal and window resize.
/// Ordinary wheel scrolling stays in the reader's control.
class DaFormScrollView extends StatefulWidget {
  const DaFormScrollView({
    super.key,
    this.padding,
    this.fadeEdges = false,
    required this.child,
  });

  final bool fadeEdges;

  final EdgeInsetsGeometry? padding;
  final Widget child;

  @override
  State<DaFormScrollView> createState() => _DaFormScrollViewState();
}

class _DaFormScrollViewState extends State<DaFormScrollView> {
  final _body = GlobalKey();
  bool _queued = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_schedule);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_schedule);
    super.dispose();
  }

  void _schedule() {
    if (_queued || _body.currentContext == null) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      final body = _body.currentContext;
      if (!mounted || body == null) return;
      final target = FocusManager.instance.primaryFocus?.context;
      if (target == null ||
          !target.mounted ||
          target.findAncestorStateOfType<_DaFormScrollViewState>() != this) {
        return;
      }
      final box = target.findRenderObject();
      final viewport = RenderAbstractViewport.maybeOf(
        body.findRenderObject()?.parent,
      );
      final position = Scrollable.of(body).position;
      if (box is! RenderBox ||
          !box.attached ||
          !box.hasSize ||
          viewport == null ||
          !position.hasContentDimensions ||
          position.outOfRange ||
          position.isScrollingNotifier.value) {
        return;
      }
      // Keep one line of context outside the fade, including a field's label.
      final margin = widget.fadeEdges ? DaScrollFade.verticalExtent + 18 : 12.0;
      final free = position.viewportDimension - box.size.height;
      if (free < 0) return;
      final gap = margin.clamp(0.0, free / 2);
      final top = viewport.getOffsetToReveal(box, 0).offset;
      final lower = top + gap - free;
      final upper = top - gap;
      final next = position.pixels
          .clamp(lower, upper)
          .clamp(position.minScrollExtent, position.maxScrollExtent);
      if ((next - position.pixels).abs() > .5) position.jumpTo(next);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    if (isTouchMobileDevice(context)) {
      return SingleChildScrollView(
        padding: widget.padding,
        child: widget.child,
      );
    }
    final form = NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _schedule();
        return false;
      },
      child: SizeChangedLayoutNotifier(
        child: SingleChildScrollView(
          padding: widget.padding,
          child: KeyedSubtree(key: _body, child: widget.child),
        ),
      ),
    );
    return widget.fadeEdges ? DaScrollFade(child: form) : form;
  }
}
