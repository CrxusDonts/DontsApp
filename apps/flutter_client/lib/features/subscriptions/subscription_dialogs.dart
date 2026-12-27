// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/workspace_shell.dart';
import '../../app/workspace_theme.dart';
import '../../ui/core/ui_core.dart';
import 'subscription_controller.dart';
import 'subscription_models.dart';
import 'subscription_sources.dart';

part 'subscription_excerpt_dialog.dart';
part 'subscription_management.dart';
part 'subscription_group_name.dart';
part 'subscription_opml_dialog.dart';

Future<T?> _subscriptionOverlay<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  final small = MediaQuery.sizeOf(context).width < 720;
  if (small) {
    return showDaBottomSheet<T>(
      context: context,
      builder: (sheetContext) =>
          ensureDaShadTheme(sheetContext, child: builder(sheetContext)),
    );
  }
  return showDaDialog<T>(
    context: context,
    builder: (dialogContext) {
      final da = dialogContext.da;
      return ensureDaShadTheme(
        dialogContext,
        child: Dialog(
          backgroundColor: da.readingSurfaceSolid,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: da.borderRadiusHeroPanel,
            side: BorderSide(color: daOverlayRimColor(da), width: 0.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 490),
            child: builder(dialogContext),
          ),
        ),
      );
    },
  );
}

class _OverlayBody extends StatelessWidget {
  const _OverlayBody({
    required this.title,
    required this.children,
    this.onClose,
  });
  final VoidCallback? onClose;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final isSheet = MediaQuery.sizeOf(context).width < 720;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        isSheet ? 4 : 20,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isSheet) const DaSheetGrabber(),
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: context.da.uiTextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              WorkspaceIconButton(
                tooltip: '关闭',
                icon: LucideIcons.x,
                size: 32,
                iconSize: 16,
                onPressed: onClose ?? () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}

ButtonStyle _primaryGlowStyle(DaTokens da) => FilledButton.styleFrom(
  backgroundColor: da.action,
  foregroundColor: da.onAction,
  minimumSize: const Size(0, 44),
  shape: RoundedRectangleBorder(borderRadius: da.borderRadiusControl),
);

Future<SubscriptionSource?> showAddSubscription(
  BuildContext context,
  SubscriptionController controller, {
  String initialUrl = '',
}) => _subscriptionOverlay<SubscriptionSource>(
  context,
  builder: (_) =>
      _AddSubscription(controller: controller, initialUrl: initialUrl),
);

class _AddSubscription extends StatefulWidget {
  const _AddSubscription({required this.controller, required this.initialUrl});
  final SubscriptionController controller;
  final String initialUrl;

  @override
  State<_AddSubscription> createState() => _AddSubscriptionState();
}

class _AddSubscriptionState extends State<_AddSubscription> {
  late final _url = TextEditingController(text: widget.initialUrl);
  final _newGroupName = TextEditingController();
  late String? _group = widget.controller.scope.groupId;
  final List<SubscriptionGroup> _extraGroups = [];
  List<SubscriptionCandidate> _candidates = const [];
  int _selected = 0;
  bool _busy = false;
  bool _creatingGroup = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _newGroupName.dispose();
    super.dispose();
  }

  Future<void> _discover() async {
    if (_busy || !widget.controller.active) return;
    final uri = normalizeSubscriptionInputUri(_url.text);
    if (uri == null) {
      setState(() => _error = '请输入公开的网页、RSS 或 Atom 地址（如 example.com）。');
      return;
    }
    final value = uri.toString();
    _url.text = value;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final items = await widget.controller.api.discover(value);
      if (!mounted) return;
      if (items.isEmpty) {
        setState(() => _error = '没有发现订阅源。请粘贴 RSS 或 Atom 的直接地址。');
        return;
      }
      setState(() {
        _candidates = items;
        _selected = 0;
      });
    } on Exception catch (error) {
      if (mounted) {
        setState(
          () => _error =
              '${subscriptionError(error, '无法发现订阅。')} 可尝试直接粘贴 RSS 或 Atom 地址。',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createInlineGroup() async {
    final trimmed = _newGroupName.text.trim();
    if (_busy || trimmed.isEmpty || !widget.controller.active) return;
    if (trimmed.runes.length > 100) {
      setState(() => _error = '分组名应为 1 至 100 个字符。');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final created = await widget.controller.api.saveGroup(trimmed);
      if (!mounted) return;
      setState(() {
        _extraGroups.add(created);
        _group = created.id;
        _newGroupName.clear();
        _creatingGroup = false;
      });
      await widget.controller.loadOverview();
    } on Exception catch (error) {
      if (mounted) {
        setState(() => _error = subscriptionError(error, '创建分组失败，请重试。'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  SubscriptionSource? _existing(SubscriptionCandidate candidate) => widget
      .controller
      .overview
      .sources
      .where((item) => item.feedUrl == candidate.feedUrl)
      .firstOrNull;

  Future<void> _save() async {
    if (_busy || !widget.controller.active) return;
    final candidate = _candidates[_selected];
    final existing = _existing(candidate);
    if (existing != null && existing.active) {
      Navigator.pop(context, existing);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved = await widget.controller.api.subscribe(
        candidate.feedUrl,
        _group,
      );
      if (mounted && widget.controller.active) Navigator.pop(context, saved);
    } on Exception catch (error) {
      if (mounted) {
        setState(() => _error = subscriptionError(error, '订阅失败，请重试。'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final candidate = _candidates.isEmpty ? null : _candidates[_selected];
    final existing = candidate == null ? null : _existing(candidate);
    return _OverlayBody(
      title: candidate == null ? '添加订阅' : '确认订阅',
      children: [
        DaAnimatedSize(
          duration: DaMotion.fluidDuration,
          curve: DaMotion.fluidCurve,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (candidate == null) ...[
                Text(
                  '网站或订阅地址',
                  style: da.uiTextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: da.ink2,
                  ),
                ),
                const SizedBox(height: 6),
                ShadInput(
                  key: const ValueKey('subscription-discover-url'),
                  controller: _url,
                  autofocus: MediaQuery.sizeOf(context).width >= 720,
                  enabled: !_busy,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _discover(),
                  placeholder: const Text('https://example.com'),
                ),
                const SizedBox(height: 12),
              ] else ...[
                if (_candidates.length > 1) ...[
                  DaSelect<int>(
                    label: '发现的订阅源',
                    value: _selected,
                    enabled: !_busy,
                    options: [
                      for (var i = 0; i < _candidates.length; i++)
                        DaSelectOption<int>(
                          value: i,
                          label: _candidates[i].title,
                          icon: LucideIcons.rss,
                        ),
                    ],
                    onChanged: (i) => setState(() {
                      _selected = i ?? 0;
                      _error = null;
                    }),
                  ),
                  const SizedBox(height: 12),
                ],
                Row(
                  children: [
                    Icon(LucideIcons.rss, size: 18, color: da.accentFg),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        candidate.title,
                        style: da.uiTextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  subscriptionHttpUri(candidate.siteUrl ?? candidate.feedUrl)
                          ?.host ??
                      '',
                  style: da.uiTextStyle(fontSize: 13, color: da.ink2),
                ),
                SelectableText(
                  candidate.feedUrl,
                  style: da.uiTextStyle(fontSize: 12, color: da.ink2),
                ),
                const SizedBox(height: 12),
                Text(
                  candidate.recentTitles.isEmpty ? '来源暂时没有文章' : '最近更新',
                  style: da.uiTextStyle(fontSize: 13, color: da.ink2),
                ),
                for (final title in candidate.recentTitles)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (existing?.active != true) ...[
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: SubscriptionGroupField(
                          groups: [
                            ...widget.controller.overview.groups,
                            for (final g in _extraGroups)
                              if (!widget.controller.overview.groups.any(
                                (item) => item.id == g.id,
                              ))
                                g,
                          ],
                          groupId: _group,
                          onChanged: _busy
                              ? null
                              : (groupId) => setState(() => _group = groupId),
                        ),
                      ),
                      const SizedBox(width: 8),
                      daButton(
                        variant: ShadButtonVariant.ghost,
                        size: ShadButtonSize.sm,
                        onPressed: _busy
                            ? null
                            : () => setState(
                                () => _creatingGroup = !_creatingGroup,
                              ),
                        child: const Text('新建分组'),
                      ),
                    ],
                  ),
                  if (_creatingGroup) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: ShadInput(
                            controller: _newGroupName,
                            enabled: !_busy,
                            placeholder: const Text('输入新分组名称'),
                            onSubmitted: (_) => _createInlineGroup(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        daButton(
                          variant: ShadButtonVariant.outline,
                          size: ShadButtonSize.sm,
                          onPressed: _busy ? null : _createInlineGroup,
                          child: const Text('创建'),
                        ),
                      ],
                    ),
                  ],
                ] else ...[
                  const SizedBox(height: 12),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: DaStatusPill(
                      label: '已订阅',
                      tone: DaStatusTone.success,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
        if (_error case final error?) ...[
          DaBanner(
            message: error,
            tone: DaStatusTone.danger,
            rounded: true,
            bordered: true,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
          const SizedBox(height: 12),
        ],
        FilledButton(
          key: const ValueKey('subscription-discover-confirm'),
          onPressed: _busy
              ? null
              : candidate == null
              ? _discover
              : _save,
          style: _primaryGlowStyle(da),
          child: DaBusyLabel(
            busy: _busy,
            label: candidate == null
                ? '查找订阅'
                : existing?.active == true
                ? '打开来源'
                : existing != null
                ? '重新订阅'
                : '订阅',
            busyLabel: candidate == null ? '正在查找…' : '正在验证…',
            style: da.uiTextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: da.onAction,
            ),
          ),
        ),
        if (candidate != null) ...[
          const SizedBox(height: 8),
          daButton(
            variant: ShadButtonVariant.ghost,
            onPressed: _busy
                ? null
                : () => setState(() {
                    _candidates = const [];
                    _error = null;
                  }),
            child: const Text('修改地址'),
          ),
        ],
      ],
    );
  }
}

class SubscriptionGroupField extends StatelessWidget {
  const SubscriptionGroupField({
    super.key,
    required this.groups,
    required this.groupId,
    required this.onChanged,
  });
  final List<SubscriptionGroup> groups;
  final String? groupId;
  final ValueChanged<String?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final resolved = groups.any((group) => group.id == groupId) ? groupId! : '';
    return DaSelect<String>(
      label: '分组',
      value: resolved,
      enabled: onChanged != null,
      options: [
        const DaSelectOption<String>(
          value: '',
          label: '未分组',
          icon: LucideIcons.layers,
        ),
        for (final group in groups)
          DaSelectOption<String>(
            value: group.id,
            label: group.name,
            icon: LucideIcons.folder,
          ),
      ],
      onChanged: onChanged == null
          ? null
          : (value) =>
                onChanged!(value == null || value.isEmpty ? null : value),
    );
  }
}

Future<SubscriptionScope?> showSubscriptionScope(
  BuildContext context,
  SubscriptionOverview overview,
  SubscriptionScope scope,
) => _subscriptionOverlay<SubscriptionScope>(
  context,
  builder: (context) => _OverlayBody(
    title: '选择来源',
    children: [
      SubscriptionSources(
        overview: overview,
        selected: scope,
        onSelect: (scope) => Navigator.pop(context, scope),
        collapsible: false,
      ),
    ],
  ),
);
