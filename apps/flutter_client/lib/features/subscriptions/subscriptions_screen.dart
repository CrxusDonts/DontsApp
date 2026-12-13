import 'dart:async';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/responsive_layout.dart';
import '../../app/workspace_shell.dart';
import '../../data/account_preferences.dart';
import '../../data/api_client.dart';
import '../../ui/core/ui_core.dart';
import 'subscription_api.dart';
import 'subscription_article.dart';
import 'subscription_controller.dart';
import 'subscription_dialogs.dart';
import 'subscription_entry_list.dart';
import 'subscription_models.dart';
import 'subscription_sources.dart';

part 'subscription_screen_actions.dart';
part 'subscription_screen_views.dart';

class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({
    super.key,
    required this.api,
    required this.preferences,
    required this.onOpenCapture,
    this.mobileTopBar,
  });

  final ApiClient api;
  final AccountPreferences preferences;
  final void Function(String id, {required bool trashed}) onOpenCapture;
  final Widget? mobileTopBar;

  @override
  State<SubscriptionsScreen> createState() => SubscriptionsScreenState();
}

class SubscriptionsScreenState extends State<SubscriptionsScreen>
    with WidgetsBindingObserver {
  static const _path = '/subscriptions';
  late final _reader = SubscriptionController(
    SubscriptionApi(widget.api),
    widget.api.sessionGuard(),
  );
  final _readerFocus = FocusNode(debugLabel: '订阅阅读器');
  final _pageStorage = PageStorageBucket();
  final _entryListKey = GlobalKey();
  final _feedAddress = TextEditingController();
  WorkspaceSidebarSlotController? _slot;
  bool _focusMode = false;
  bool _single = true;
  bool _batchPending = false;
  bool _hasModal = false;

  @override
  void initState() {
    super.initState();
    _reader.addListener(_update);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_reader.initialize());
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

  void _update() {
    if (mounted) setState(() {});
  }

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
    WidgetsBinding.instance.removeObserver(this);
    _slot?.unbind(_path, this);
    _reader.dispose();
    _readerFocus.dispose();
    _feedAddress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mode = workspaceViewportModeOf(context);
    final isDesktop = mode == WorkspaceViewportMode.desktop;
    final isFoldable = mode == WorkspaceViewportMode.foldableWide;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final fontScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final desktopSources =
        isDesktop && screenWidth >= 1060 + 95 * math.max(0.0, fontScale - 1);
    final hinge = verticalHingeBounds(context);
    final leftNeed = 240.0 + 70 * math.max(0.0, fontScale - 1);
    final rightNeed = 357.0 + 105 * math.max(0.0, fontScale - 1);
    final foldableSplit = hinge == null
        ? screenWidth - kWorkspaceFoldableRailWidth >= leftNeed + rightNeed + 32
        : hinge.left - kWorkspaceFoldableRailWidth >= leftNeed + 8 &&
              screenWidth - hinge.right >= rightNeed + 8;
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

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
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
        _single = (!isDesktop && !isFoldable) || compactFoldable || !canSplit;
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
        if (split && _reader.selection == null && _reader.entries.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                _reader.selection == null &&
                _reader.entries.isNotEmpty) {
              unawaited(_reader.open(_reader.entries.first.id, preview: true));
            }
          });
        }

        var left = 0.0;
        var contentWidth = panelWidth;
        if (!split && hingeWithin) {
          final rightWidth = panelWidth - foldEnd;
          if (rightWidth >= foldStart) {
            left = foldEnd + 4;
            contentWidth = rightWidth - 4;
          } else {
            contentWidth = foldStart - 4;
          }
        }
        final listWidth = !split
            ? contentWidth
            : hingeWithin
            ? foldStart - 6
            : (panelWidth * 0.32)
                  .clamp(
                    leftNeed,
                    math.max(leftNeed, panelWidth - rightNeed - 12),
                  )
                  .toDouble();
        final detailLeft = !split
            ? left
            : hingeWithin
            ? foldEnd + 6
            : listWidth + 12;
        final detailWidth = !split ? contentWidth : panelWidth - detailLeft;
        final navVisible =
            !_focusMode &&
            showList &&
            ((!isDesktop && !isFoldable) || (isDesktop && !desktopSources));
        return Padding(
          padding: EdgeInsets.fromLTRB(
            nominalMargin,
            isDesktop ? 8 : 3,
            nominalMargin,
            math.max(8, MediaQuery.paddingOf(context).bottom),
          ),
          child: Column(
            children: [
              if (navVisible)
                widget.mobileTopBar ??
                    const WorkspaceMobileTopBar(
                      currentPath: _path,
                      padding: EdgeInsets.zero,
                    ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      left: left,
                      top: _single && !showList
                          ? kWorkspaceMobileTopBarHeight
                          : 0,
                      bottom: 0,
                      width: listWidth,
                      child: ExcludeFocus(
                        excluding: !showList,
                        child: Offstage(
                          offstage: !showList,
                          child: _buildListPane(context, compact: !split),
                        ),
                      ),
                    ),
                    Positioned(
                      left: detailLeft,
                      top: 0,
                      bottom: 0,
                      width: detailWidth,
                      child: ExcludeFocus(
                        excluding: !showArticle,
                        child: Offstage(
                          offstage: !showArticle,
                          child: Focus(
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
                                  width: detailWidth,
                                  single: _single && !_focusMode,
                                  supportFocus: isDesktop || _focusMode,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
