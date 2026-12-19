import 'dart:async';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:multi_split_view/multi_split_view.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/responsive_layout.dart';
import '../../app/workspace_shell.dart';
import '../../app/workspace_theme.dart';
import '../../data/account_preferences.dart';
import '../../data/api_client.dart';
import '../../platform/window_chrome.dart';
import '../../ui/core/ui_core.dart';
import 'subscription_api.dart';
import 'subscription_article.dart';
import 'subscription_article_blocks.dart';
import 'subscription_controller.dart';
import 'subscription_dialogs.dart';
import 'subscription_entry_list.dart';
import 'subscription_models.dart';
import 'subscription_sources.dart';

part 'subscription_article_pane.dart';
part 'subscription_screen_actions.dart';
part 'subscription_screen_views.dart';

class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({
    super.key,
    required this.api,
    required this.preferences,
    required this.onOpenCapture,
    this.mobileTopBar,
    this.layoutPreferences,
    this.chromeController,
  });

  final ApiClient api;
  final AccountPreferences preferences;
  final void Function(String id, {required bool trashed}) onOpenCapture;
  final Widget? mobileTopBar;
  final SharedPreferencesAsync? layoutPreferences;
  final WindowChromeController? chromeController;

  @override
  State<SubscriptionsScreen> createState() => SubscriptionsScreenState();
}

class SubscriptionsScreenState extends State<SubscriptionsScreen>
    with WidgetsBindingObserver {
  static const _path = '/subscriptions';
  static const _listAreaId = 'subscription-list';
  static const _articleAreaId = 'subscription-article';
  static const _listWidthPrefKey = 'subscriptions.listWidth';
  static const _defaultListWidth = 340.0;

  late final _reader = SubscriptionController(
    SubscriptionApi(widget.api),
    widget.api.sessionGuard(),
  );
  late final SharedPreferencesAsync _layoutPreferences =
      widget.layoutPreferences ?? SharedPreferencesAsync();
  late final MultiSplitViewController _splitController;
  final _readerFocus = FocusNode(debugLabel: '订阅阅读器');
  final _pageStorage = PageStorageBucket();
  final _entryListKey = GlobalKey();
  final _feedAddress = TextEditingController();
  final _searchQueryController = TextEditingController();
  Timer? _searchDebounce;
  WorkspaceSidebarSlotController? _slot;
  double _listWidth = _defaultListWidth;
  bool _userDraggedSplit = false;
  bool _focusMode = false;
  bool _single = true;
  bool _batchPending = false;
  bool _hasModal = false;

  WindowChromeController get _chromeController =>
      widget.chromeController ?? WindowChromeController.instance;

  @override
  void initState() {
    super.initState();
    _splitController = MultiSplitViewController(
      areas: <Area>[
        Area(id: _listAreaId, size: _listWidth, min: 240, max: 560),
        Area(id: _articleAreaId, flex: 1, min: 357),
      ],
    );
    _reader.addListener(_update);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_chromeController.initialize());
    unawaited(_restoreListWidth());
    unawaited(_reader.initialize());
  }

  @override
  void didUpdateWidget(covariant SubscriptionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chromeController != widget.chromeController) {
      unawaited(_chromeController.initialize());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final slot = WorkspaceSidebarSlotScope.maybeOf(context);
    if (!identical(slot, _slot)) {
      _slot?.unbind(_path, this);
      _slot = slot;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _reader.resume();
    } else {
      _reader.pause();
    }
  }

  Future<void> _restoreListWidth() async {
    try {
      final saved = await _layoutPreferences.getDouble(_listWidthPrefKey);
      if (!mounted || _userDraggedSplit || saved == null || !saved.isFinite) {
        return;
      }
      final clamped = saved.clamp(240.0, 560.0).toDouble();
      if ((clamped - _listWidth).abs() < 0.5) return;
      setState(() {
        _listWidth = clamped;
        _splitController.areas.first.size = clamped;
      });
    } catch (_) {
      // Keep default split width when preferences are unavailable.
    }
  }

  void _syncSplitFromController({required bool persist}) {
    final areaSize = _splitController.areas.first.size;
    if (areaSize == null || !areaSize.isFinite) return;
    _userDraggedSplit = true;
    final clamped = areaSize.clamp(240.0, 560.0).toDouble();
    _listWidth = clamped;
    if (persist) {
      unawaited(_persistListWidth(clamped));
    }
  }

  Future<void> _persistListWidth(double width) async {
    try {
      await _layoutPreferences.setDouble(_listWidthPrefKey, width);
    } catch (_) {
      // Current session already reflects the dragged split width.
    }
  }

  void _update() {
    if (mounted) setState(() {});
  }

  Future<void> openAddSubscription() => _add();

  bool handleBack() {
    if (_focusMode) {
      _updateFocus(false);
      return true;
    }
    if (_single && _reader.opened) {
      _reader.closeArticle();
      return true;
    }
    return false;
  }

  void _updateFocus(bool next) {
    if (_focusMode == next) return;
    setState(() => _focusMode = next);
    _readerFocus.requestFocus();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _slot?.unbind(_path, this);
    _splitController.dispose();
    _reader.dispose();
    _readerFocus.dispose();
    _feedAddress.dispose();
    _searchQueryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final fontScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final sidebarCollapsed = WorkspaceSidebarChromeScope.isCollapsedOf(context);
    final hinge = verticalHingeBounds(context);
    final leftNeed = 240.0 + 70 * math.max(0.0, fontScale - 1);
    final rightNeed = 357.0 + 105 * math.max(0.0, fontScale - 1);

    return ensureDaShadTheme(
      context,
      child: ValueListenableBuilder<bool>(
        valueListenable: _chromeController.isFullScreen,
        builder: (context, _, _) => LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final effectiveWidth = math.min(screenWidth, width);
            final mode = workspaceViewportModeOf(
              context,
              width: effectiveWidth,
            );
            final isDesktop = mode == WorkspaceViewportMode.desktop;
            final isFoldable = mode == WorkspaceViewportMode.foldableWide;
            final desktopSources =
                isDesktop &&
                effectiveWidth >= 1060 + 95 * math.max(0.0, fontScale - 1);
            final foldableSplit = hinge == null
                ? effectiveWidth - kWorkspaceFoldableRailWidth >=
                      leftNeed + rightNeed + 32
                : hinge.left - kWorkspaceFoldableRailWidth >= leftNeed + 8 &&
                      effectiveWidth - hinge.right >= rightNeed + 8;
            final compactFoldable = isFoldable && !foldableSplit;
            _slot?.bind(
              _path,
              this,
              signature: this,
              forceHidden:
                  _focusMode ||
                  (isDesktop && !desktopSources) ||
                  (compactFoldable && _reader.opened),
              builder: _buildSidebar,
            );

            final nominalMargin = isDesktop && desktopSources ? 12.0 : 8.0;
            final panelWidth = math.max(0.0, width - nominalMargin * 2);
            final foldStart = hinge == null
                ? null
                : hinge.left - (screenWidth - width) - nominalMargin;
            final foldEnd = foldStart == null ? null : foldStart + hinge!.width;
            final hingeWithin =
                foldStart != null && foldStart > 0 && foldEnd! < panelWidth;
            final canSplit = hingeWithin
                ? foldStart >= leftNeed && panelWidth - foldEnd >= rightNeed
                : panelWidth >= leftNeed + rightNeed + 16;
            _single =
                (!isDesktop && !isFoldable) || compactFoldable || !canSplit;
            final showArticle = _focusMode || !_single || _reader.opened;
            final showList = !_focusMode && (!_single || !_reader.opened);
            final split = !_focusMode && !_single;

            if (showArticle && _reader.detail != null) {
              final detail = _reader.detail!;
              if (_reader.opened) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    unawaited(
                      _attempt(
                        () => _reader.confirmDisplayed(detail.entry.id),
                        '无法标为已读，请在文章菜单重试。',
                      ),
                    );
                  }
                });
              }
            }
            if (split &&
                _reader.selection == null &&
                _reader.entries.isNotEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted &&
                    _reader.selection == null &&
                    _reader.entries.isNotEmpty) {
                  unawaited(
                    _reader.open(_reader.entries.first.id, preview: true),
                  );
                }
              });
            }

            final showExpandControl =
                isDesktop && desktopSources && sidebarCollapsed && !_focusMode;
            final desktopTopClearance = showExpandControl
                ? kMacTitlebarHeight
                : math.max(
                    kWorkspaceFloatingMargin,
                    _chromeController.trafficLightTopClearance,
                  );
            final topInset = isDesktop
                ? (_focusMode ? 0.0 : desktopTopClearance)
                : isFoldable
                ? 12.0
                : 0.0;
            final bottomInset = math.max(
              isDesktop || isFoldable ? 12.0 : 8.0,
              MediaQuery.paddingOf(context).bottom,
            );
            final mobileNavShown =
                !_focusMode && showList && !isDesktop && !isFoldable;

            final listPane = _buildListPane(context, compact: !split);
            final articleFocus = Focus(
              focusNode: _readerFocus,
              onKeyEvent: _shortcuts,
              child: Listener(
                onPointerDown: (_) {
                  if (!_readerFocus.hasFocus) {
                    _readerFocus.requestFocus();
                  }
                },
                child: PageStorage(
                  bucket: _pageStorage,
                  child: _buildArticlePane(
                    context,
                    width: split && !hingeWithin
                        ? math.max(rightNeed, panelWidth - _listWidth - 12)
                        : panelWidth,
                    single: _single && !_focusMode,
                    supportFocus: isDesktop || _focusMode,
                  ),
                ),
              ),
            );

            Widget content;
            if (_focusMode) {
              content = articleFocus;
            } else if (split && !hingeWithin) {
              final maxAllowed = math.max(
                240.0,
                math.min(560.0, panelWidth - rightNeed - 12),
              );
              final currentSize =
                  _splitController.areas.first.size ?? _listWidth;
              if (currentSize > maxAllowed) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  final size = _splitController.areas.first.size;
                  if (size != null && size > maxAllowed) {
                    _splitController.areas.first.size = maxAllowed;
                    _listWidth = maxAllowed;
                  }
                });
              }
              content = _buildResizableSplit(
                context,
                listPane: listPane,
                articlePane: LayoutBuilder(
                  builder: (context, articleConstraints) => Focus(
                    focusNode: _readerFocus,
                    onKeyEvent: _shortcuts,
                    child: Listener(
                      onPointerDown: (_) {
                        if (!_readerFocus.hasFocus) {
                          _readerFocus.requestFocus();
                        }
                      },
                      child: PageStorage(
                        bucket: _pageStorage,
                        child: _buildArticlePane(
                          context,
                          width: articleConstraints.maxWidth,
                          single: false,
                          supportFocus: isDesktop || _focusMode,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            } else if (split && hingeWithin) {
              final listW = (foldStart - 6).clamp(0.0, panelWidth).toDouble();
              final detailLeft = foldEnd + 6;
              final detailW = math.max(0.0, panelWidth - detailLeft);
              content = Stack(
                fit: StackFit.expand,
                children: [
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: listW,
                    child: listPane,
                  ),
                  Positioned(
                    left: detailLeft,
                    top: 0,
                    bottom: 0,
                    width: detailW,
                    child: articleFocus,
                  ),
                ],
              );
            } else {
              var left = 0.0;
              var singleWidth = panelWidth;
              if (hingeWithin) {
                final rightWidth = panelWidth - foldEnd;
                if (rightWidth >= foldStart) {
                  left = foldEnd + 4;
                  singleWidth = rightWidth - 4;
                } else {
                  singleWidth = foldStart - 4;
                }
              }
              final coverList = !showList;
              content = _SinglePaneTransitionStack(
                left: left,
                width: singleWidth,
                showArticle: showArticle,
                coverList: coverList,
                listPane: listPane,
                articlePane: articleFocus,
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isDesktop && !_focusMode)
                  WindowDragArea(
                    controller: _chromeController,
                    behavior: HitTestBehavior.opaque,
                    child: SizedBox(height: topInset),
                  ),
                if (mobileNavShown)
                  widget.mobileTopBar ??
                      const WorkspaceMobileTopBar(currentPath: _path),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      nominalMargin,
                      isFoldable ? topInset : 0,
                      nominalMargin,
                      bottomInset,
                    ),
                    child: content,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildResizableSplit(
    BuildContext context, {
    required Widget listPane,
    required Widget articlePane,
  }) {
    final da = context.da;
    return MultiSplitViewTheme(
      data: MultiSplitViewThemeData(
        dividerThickness: 12.0,
        dividerHandleBuffer: 4,
      ),
      child: MultiSplitView(
        controller: _splitController,
        antiAliasingWorkaround: true,
        onDividerDragUpdate: (_) => _syncSplitFromController(persist: false),
        onDividerDragEnd: (_) => _syncSplitFromController(persist: true),
        dividerBuilder:
            (axis, index, resizable, dragging, highlighted, themeData) =>
                Center(
                  child: DaAnimatedSurface(
                    duration: DaMotion.fadeFastOf(context),
                    curve: DaMotion.tactileCurve,
                    width: 2,
                    height: dragging
                        ? 72
                        : highlighted
                        ? 48
                        : 0,
                    decoration: BoxDecoration(
                      color: dragging
                          ? da.amber
                          : highlighted
                          ? da.amber.withValues(alpha: 0.45)
                          : Colors.transparent,
                      borderRadius: da.borderRadiusFull,
                    ),
                  ),
                ),
        builder: (context, area) =>
            area.id == _listAreaId ? listPane : articlePane,
      ),
    );
  }
}
