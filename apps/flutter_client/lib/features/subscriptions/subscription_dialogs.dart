// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'subscription_controller.dart';
import 'subscription_models.dart';
import 'subscription_sources.dart';

part 'subscription_management.dart';

AnimationStyle? subscriptionOverlayAnimation(BuildContext context) =>
    DaMotion.isReduced(context) ? AnimationStyle.noAnimation : null;

Future<T?> _subscriptionOverlay<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  final small = MediaQuery.sizeOf(context).width < 720;
  if (small) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      sheetAnimationStyle: subscriptionOverlayAnimation(context),
      builder: builder,
    );
  }
  return showDialog<T>(
    context: context,
    animationStyle: subscriptionOverlayAnimation(context),
    builder: (context) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 490),
        child: builder(context),
      ),
    ),
  );
}

class _OverlayBody extends StatelessWidget {
  const _OverlayBody({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      24,
      18,
      24,
      24 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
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
            IconButton(
              tooltip: '关闭',
              icon: const Icon(LucideIcons.x, size: 18),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ...children,
      ],
    ),
  );
}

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
  late String? _group = widget.controller.scope.groupId;
  List<SubscriptionCandidate> _candidates = const [];
  int _selected = 0;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _discover() async {
    if (_busy || !widget.controller.active) return;
    final value = _url.text.trim();
    if (subscriptionHttpUri(value) == null) {
      setState(() => _error = '请输入完整的网页、RSS 或 Atom 地址。');
      return;
    }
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
        if (candidate == null) ...[
          TextField(
            controller: _url,
            key: const ValueKey('subscription-discover-url'),
            autofocus: MediaQuery.sizeOf(context).width >= 720,
            enabled: !_busy,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _discover(),
            decoration: const InputDecoration(
              labelText: '网站或订阅地址',
              hintText: 'https://example.com',
            ),
          ),
          const SizedBox(height: 12),
        ] else ...[
          if (_candidates.length > 1)
            DropdownButtonFormField<int>(
              initialValue: _selected,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '发现的订阅源'),
              items: [
                for (var i = 0; i < _candidates.length; i++)
                  DropdownMenuItem(
                    value: i,
                    child: Text(
                      _candidates[i].title,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _busy
                  ? null
                  : (i) => setState(() {
                      _selected = i ?? 0;
                      _error = null;
                    }),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(LucideIcons.rss, size: 18, color: da.amber),
              const SizedBox(width: 9),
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
          const SizedBox(height: 6),
          Text(
            subscriptionHttpUri(candidate.siteUrl ?? candidate.feedUrl)?.host ??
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
              padding: const EdgeInsets.only(top: 5),
              child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          if (existing?.active != true) ...[
            const SizedBox(height: 14),
            SubscriptionGroupField(
              groups: widget.controller.overview.groups,
              groupId: _group,
              onChanged: _busy
                  ? null
                  : (groupId) => setState(() => _group = groupId),
            ),
          ] else ...[
            const SizedBox(height: 12),
            const Text('已订阅'),
          ],
          const SizedBox(height: 12),
        ],
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: da.uiTextStyle(fontSize: 13, color: da.danger),
              ),
            ),
          ),
        FilledButton(
          key: const ValueKey('subscription-discover-confirm'),
          onPressed: _busy
              ? null
              : candidate == null
              ? _discover
              : _save,
          style: FilledButton.styleFrom(
            backgroundColor: da.glow,
            foregroundColor: da.onGlow,
            minimumSize: const Size(0, 44),
          ),
          child: Text(
            _busy
                ? (candidate == null ? '正在查找…' : '正在验证…')
                : candidate == null
                ? '查找订阅'
                : existing?.active == true
                ? '打开来源'
                : existing != null
                ? '重新订阅'
                : '订阅',
          ),
        ),
        if (candidate != null)
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _candidates = const [];
                    _error = null;
                  }),
            child: const Text('修改地址'),
          ),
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
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    initialValue: groups.any((group) => group.id == groupId) ? groupId : '',
    isExpanded: true,
    decoration: const InputDecoration(labelText: '分组'),
    items: [
      const DropdownMenuItem(value: '', child: Text('未分组')),
      for (final group in groups)
        DropdownMenuItem(
          value: group.id,
          child: Text(group.name, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: onChanged == null
        ? null
        : (value) => onChanged!(value == '' ? null : value),
  );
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
  String? _error;

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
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
  Widget build(BuildContext context) => _OverlayBody(
    title: '选择摘录',
    children: [
      const Text('文章超过收集箱长度限制。请从下方原文连续选取一段。'),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: context.da.well,
          borderRadius: context.da.borderRadiusRibbon,
        ),
        constraints: const BoxConstraints(maxHeight: 250),
        child: SingleChildScrollView(
          child: SelectableText(
            widget.markdown,
            onSelectionChanged: (selection, _) {
              if (selection.isValid && !selection.isCollapsed) {
                _editor.text = selection.textInside(widget.markdown);
              }
            },
          ),
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _editor,
        minLines: 2,
        maxLines: 4,
        decoration: InputDecoration(labelText: '要存入的原文摘录', errorText: _error),
      ),
      const SizedBox(height: 12),
      FilledButton(onPressed: _submit, child: const Text('存入摘录')),
    ],
  );
}
