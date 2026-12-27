// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/api_client.dart';
import '../../ui/core/ui_core.dart';

import 'blog_pane.dart';
import 'blog_share_row.dart';
import 'blog_screen_dialogs.dart';
import 'document_share_api.dart';
import 'document_share_dialog.dart';

/// Centralized private share links management tab inside [BlogScreen].
class BlogSharesPane extends StatefulWidget {
  const BlogSharesPane({
    super.key,
    required this.api,
    required this.active,
    this.onOpenDocument,
  });

  final ApiClient api;
  final bool active;
  final void Function(String documentId)? onOpenDocument;

  @override
  State<BlogSharesPane> createState() => _BlogSharesPaneState();
}

enum _ShareFilter {
  all('全部状态'),
  live('分享中'),
  disabled('已关闭'),
  expired('已过期'),
  trashed('原文在回收站');

  const _ShareFilter(this.label);
  final String label;

  bool accepts(DocumentShareItem item) => switch (this) {
    all => true,
    live => item.isAccessible,
    disabled => item.documentActive && !item.enabled && !item.expired,
    expired => item.documentActive && item.expired,
    trashed => !item.documentActive,
  };
}

class _BlogSharesPaneState extends State<BlogSharesPane> {
  late DocumentShareApi _service = DocumentShareApi(widget.api);
  List<DocumentShareItem> _items = const [];
  bool _loaded = false;
  bool _loading = false;
  String? _busyId;
  String? _copiedId;
  String? _error;
  final _query = TextEditingController();
  _ShareFilter _filter = _ShareFilter.all;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.active) _load();
  }

  @override
  void didUpdateWidget(covariant BlogSharesPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api) {
      _service = DocumentShareApi(widget.api);
      _items = const [];
      _loaded = false;
      _loading = false;
      _error = null;
      _busyId = null;
      _copiedId = null;
      _filter = _ShareFilter.all;
      _query.clear();
    }
    if (widget.active && (!oldWidget.active || !_loaded)) {
      _load();
    }
  }

  bool _isCurrent(DocumentShareApi request) => mounted && request == _service;

  Future<void> _load() async {
    if (_loading || _busyId != null) return;
    final request = _service;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await request.list();
      if (!_isCurrent(request)) return;
      setState(() {
        _items = list;
        _loaded = true;
      });
    } catch (_) {
      if (_isCurrent(request)) setState(() => _error = '暂时无法读取分享链接，请刷新重试。');
    } finally {
      if (_isCurrent(request)) setState(() => _loading = false);
    }
  }

  Future<void> _toggleItem(DocumentShareItem item) async {
    if (_loading || _busyId != null) return;
    final request = _service;
    if (item.expired) {
      await _openDialog(item);
      return;
    }
    setState(() {
      _busyId = item.id;
      _error = null;
    });
    try {
      final saved = await request.upsert(
        item.documentId,
        enabled: !item.enabled,
        expirationPolicy: 'keep',
        baseRevision: item.revision,
      );
      if (!_isCurrent(request)) return;
      setState(() {
        _items = _items
            .map((e) => e.id == item.id ? e.copyWithView(saved) : e)
            .toList(growable: false);
      });
    } catch (_) {
      if (_isCurrent(request)) setState(() => _error = '分享状态未更新，请刷新后重试。');
    } finally {
      if (_isCurrent(request)) setState(() => _busyId = null);
    }
  }

  Future<void> _deleteItem(DocumentShareItem item) async {
    if (_loading || _busyId != null) return;
    final request = _service;
    final title = item.documentTitle.trim().isEmpty
        ? '未命名页面'
        : item.documentTitle.trim();
    final ok = await showBlogConfirmDialog(
      context,
      '删除「$title」的分享链接后，原链接将立即失效且无法恢复。',
      destructive: true,
    );
    if (!ok || !_isCurrent(request)) return;
    setState(() {
      _busyId = item.id;
      _error = null;
    });
    try {
      await request.delete(item.documentId);
      if (!_isCurrent(request)) return;
      setState(() {
        _items = _items.where((e) => e.id != item.id).toList(growable: false);
      });
    } catch (_) {
      if (_isCurrent(request)) setState(() => _error = '未能删除分享链接，请刷新后重试。');
    } finally {
      if (_isCurrent(request)) setState(() => _busyId = null);
    }
  }

  Future<void> _openDialog(DocumentShareItem item) {
    final request = _service;
    return showDocumentShareDialog(
      context,
      api: widget.api,
      documentId: item.documentId,
      documentTitle: item.documentTitle,
      disabledReason: item.documentActive ? null : '原文档位于回收站，请先恢复后再开启分享。',
      onChanged: (updated) {
        if (!_isCurrent(request)) return;
        setState(() {
          if (updated == null) {
            _items = _items
                .where((e) => e.documentId != item.documentId)
                .toList(growable: false);
          } else {
            _items = _items
                .map(
                  (e) => e.documentId == item.documentId
                      ? e.copyWithView(updated)
                      : e,
                )
                .toList(growable: false);
          }
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final request = _service;
    final keyword = _query.text.trim().toLowerCase();
    final filtered = _items
        .where((item) {
          if (!_filter.accepts(item)) return false;
          if (keyword.isEmpty) return true;
          final title = item.documentTitle.trim().isEmpty
              ? '未命名页面'
              : item.documentTitle.trim();
          return title.toLowerCase().contains(keyword);
        })
        .toList(growable: false);

    return BlogPane(
      title: '分享链接',
      description: '无需发布博客。私密只读链接会同步文章最新保存的内容。',
      lazy: true,
      children: [
        BlogListFilters<_ShareFilter>(
          search: DaSearchField(
            key: const ValueKey('blog-share-search'),
            controller: _query,
            hint: '搜索已分享文章标题',
            clearLabel: '清空分享搜索',
            onClear: () => setState(_query.clear),
            onChanged: (_) => setState(() {}),
          ),
          selectKey: const ValueKey('blog-share-status'),
          label: '分享状态',
          value: _filter,
          options: [
            for (final filter in _ShareFilter.values)
              DaSelectOption(value: filter, label: filter.label),
          ],
          onChanged: (filter) =>
              setState(() => _filter = filter ?? _ShareFilter.all),
          action: DaIconButton(
            tooltip: '刷新分享链接',
            size: 36,
            icon: LucideIcons.refreshCw,
            busy: _loading,
            onPressed: _loading || _busyId != null ? null : _load,
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            _error!,
            style: da.uiTextStyle(fontSize: 12.5, color: da.danger),
          ),
        ],
        const SizedBox(height: 16),
        if (_loading && !_loaded)
          DaSkeleton(
            enabled: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (var i = 0; i < 3; i++) ...<Widget>[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: da.well,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: da.hairline, width: 0.5),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '公开分享文档标题占位文案',
                          style: da.uiTextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: da.fg,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'https://app.ddonts.com/s/placeholder-token',
                          style: da.uiTextStyle(
                            fontSize: 12,
                            color: da.fgMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (i < 2) const SizedBox(height: 10),
                ],
              ],
            ),
          )
        else if (filtered.isEmpty && _error == null)
          DaEmptyState(
            icon: LucideIcons.link2,
            title: _items.isEmpty ? '还没有分享链接' : '没有匹配的分享链接',
            description: _items.isEmpty
                ? '在文章右上角菜单选择「分享链接」即可创建。'
                : '尝试清空搜索词或切换分享状态。',
          )
        else
          for (final item in filtered) ...[
            BlogShareRow(
              key: ValueKey(item.id),
              item: item,
              busy: _busyId != null || _loading,
              copied: _copiedId == item.id,
              onOpenDocument:
                  item.documentActive && widget.onOpenDocument != null
                  ? () => widget.onOpenDocument!(item.documentId)
                  : null,
              onCopy: () async {
                try {
                  await Clipboard.setData(ClipboardData(text: item.url));
                } catch (_) {
                  if (_isCurrent(request)) setState(() => _error = '复制失败，请重试。');
                  return;
                }
                if (!_isCurrent(request)) return;
                setState(() {
                  _copiedId = item.id;
                  _error = null;
                });
                Future<void>.delayed(const Duration(seconds: 2), () {
                  if (_isCurrent(request) && _copiedId == item.id) {
                    setState(() => _copiedId = null);
                  }
                });
              },
              onOpenLink: () async {
                final uri = Uri.tryParse(item.url);
                try {
                  if (uri != null &&
                      await launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                      )) {
                    return;
                  }
                } catch (_) {
                  // Some platforms throw when no handler is installed.
                }
                if (_isCurrent(request)) {
                  setState(() => _error = '未能打开链接，请复制后在浏览器中打开。');
                }
              },
              onToggle: () => _toggleItem(item),
              onManage: () => _openDialog(item),
              onDelete: () => _deleteItem(item),
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }
}
