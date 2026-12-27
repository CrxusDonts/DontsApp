// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../data/api_client.dart';
import '../../ui/core/ui_core.dart';
import 'settings_ui_helpers.dart';

class TrashSettings extends StatefulWidget {
  const TrashSettings({super.key, required this.api, this.onRestored});
  final ApiClient api;
  final ValueChanged<bool>? onRestored;

  @override
  State<TrashSettings> createState() => _TrashSettingsState();
}

enum _TrashFailure {
  load('回收站加载失败，请重试。'),
  more('无法加载更多项目，请重试。'),
  restore('未能确认恢复结果，请刷新列表核对。', refresh: true),
  delete('未能确认删除结果，请刷新列表核对。', refresh: true);

  const _TrashFailure(this.message, {this.refresh = false});
  final String message;
  final bool refresh;
}

class _TrashTabState {
  List<Map<String, dynamic>> items = [];
  int page = 0;
  int total = 0;
  String? cursor;
  _TrashFailure? error;
  bool loaded = false;
  bool loading = false;
  int generation = 0;
}

class _TrashSettingsState extends State<TrashSettings> {
  final _pages = _TrashTabState();
  final _captures = _TrashTabState();
  bool captures = false, acting = false;

  _TrashTabState _bucket(bool isCaptures) => isCaptures ? _captures : _pages;

  @override
  void initState() {
    super.initState();
    load(forCaptures: false);
  }

  Future<void> load({bool append = false, bool? forCaptures}) async {
    final selected = forCaptures ?? captures;
    final state = _bucket(selected);
    if (state.loading) return;
    final version = ++state.generation;
    setState(() {
      state.loading = true;
      state.error = null;
    });
    try {
      final result = Map<String, dynamic>.from(
        await widget.api.get(
          selected ? '/api/v1/captures' : '/api/v1/trash',
          query: selected
              ? {
                  'view': 'trashed',
                  'limit': 50,
                  if (append && state.cursor != null) 'cursor': state.cursor,
                }
              : {'page': append ? state.page + 1 : 1, 'pageSize': 50},
        ) as Map,
      );
      if (!mounted || version != state.generation) return;
      final list = (result['items'] as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      // Validate pagination before replacing the visible list or its retry cursor.
      final cursor = selected ? result['nextCursor'] as String? : null;
      final page = selected ? 0 : result['page'] as int;
      final total = selected ? 0 : result['total'] as int;
      setState(() {
        state.items = append ? [...state.items, ...list] : list;
        state.loaded = true;
        state.cursor = cursor;
        state.page = page;
        state.total = total;
      });
    } catch (_) {
      if (mounted && version == state.generation) {
        setState(() {
          state.error = append ? _TrashFailure.more : _TrashFailure.load;
        });
      }
    } finally {
      if (mounted && version == state.generation) {
        setState(() => state.loading = false);
      }
    }
  }

  void select(bool value) {
    if (value == captures || acting) return;
    setState(() => captures = value);
    final next = _bucket(value);
    if (!next.loaded && !next.loading && next.error == null) {
      load(forCaptures: value);
    }
  }

  Future<void> restore(
    Map<String, dynamic> item, {
    required bool isCaptures,
  }) async {
    final state = _bucket(isCaptures);
    if (acting || state.loading) return;
    setState(() {
      acting = true;
      state.error = null;
    });
    try {
      final id = Uri.encodeComponent(item['id'] as String);
      await widget.api.post(
        isCaptures
            ? '/api/v1/captures/$id/restore'
            : '/api/v1/trash/$id/restore',
        data: isCaptures ? null : {'baseRevision': item['revision']},
      );
      if (!mounted) return;
      setState(() => acting = false);
      widget.onRestored?.call(isCaptures);
      await load(forCaptures: isCaptures);
    } catch (_) {
      if (mounted) {
        setState(() {
          acting = false;
          state.error = _TrashFailure.restore;
        });
      }
    }
  }

  Future<void> permanentDelete(
    Map<String, dynamic> item, {
    required bool isCaptures,
  }) async {
    final state = _bucket(isCaptures);
    if (acting || state.loading) return;
    final title = _itemTitle(item, isCaptures: isCaptures);
    final da = context.da;
    final confirmed = await showDaDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('永久删除'),
        content: Text('确定永久删除“$title”？此操作无法撤销。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: da.dangerSolid,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认永久删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      acting = true;
      state.error = null;
    });
    try {
      final rawId = '${item['id'] ?? ''}';
      final id = Uri.encodeComponent(rawId);
      try {
        await widget.api.delete(
          isCaptures ? '/api/v1/captures/$id' : '/api/v1/trash/$id',
        );
      } on ApiException catch (e) {
        if (e.statusCode != 404 && e.code != 'not_found') rethrow;
      }
      if (!mounted) return;
      setState(() {
        acting = false;
        state.items = state.items.where((row) => row['id'] != rawId).toList();
      });
      await load(forCaptures: isCaptures);
    } catch (_) {
      if (mounted) {
        setState(() {
          acting = false;
          state.error = _TrashFailure.delete;
        });
      }
    }
  }

  String _itemTitle(Map<String, dynamic> item, {required bool isCaptures}) {
    for (final key
        in isCaptures ? ['title', 'displayTitle', 'rawText'] : ['title']) {
      final text = daNonEmptyString(item[key]);
      if (text != null) return text;
    }
    return isCaptures ? '无标题卡片' : '无标题';
  }

  String _itemTime(Map<String, dynamic> item) {
    final raw = item['trashedAt'] ?? item['updatedAt'];
    final formatted = formatChineseDateTime(raw);
    return formatted.isEmpty ? '' : '移入于 $formatted';
  }

  Widget _buildSkeleton() => DaSkeleton(
    enabled: true,
    child: SettingsGroup(
      children: <Widget>[
        for (var i = 0; i < 3; i++)
          const SettingsRow(
            title: '正在读取已删除项目名称',
            description: '移入于 2026年11月24日 12:00',
            trailing: SizedBox(width: 52, height: 26),
          ),
      ],
    ),
  );

  Widget _buildTabBody(BuildContext context, {required bool isCaptures}) {
    final da = context.da;
    final state = _bucket(isCaptures);
    final hasMore = isCaptures
        ? state.cursor != null
        : state.page * 50 < state.total;
    return ExcludeFocus(
      excluding: captures != isCaptures,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (state.error case final failure?)
            DaBanner.notice(
              message: failure.message,
              tone: DaStatusTone.danger,
              trailing: ShadButton.outline(
                size: ShadButtonSize.sm,
                enabled: !state.loading,
                onPressed: state.loading
                    ? null
                    : () => load(
                        append: failure == _TrashFailure.more,
                        forCaptures: isCaptures,
                      ),
                child: Text(failure.refresh ? '刷新列表' : '重试'),
              ),
            ),
          if (state.loading && state.items.isEmpty)
            _buildSkeleton()
          else if (state.items.isEmpty && state.error == null)
            DaGlassPanel(
              radius: da.radiusPanel,
              child: DaEmptyState(
                icon: LucideIcons.trash2,
                title: '回收站为空',
                description: isCaptures ? '没有已移入回收站的收集卡片。' : '没有已移入回收站的页面。',
              ),
            )
          else if (state.items.isNotEmpty)
            SettingsGroup(
              title: isCaptures ? '已删除收集卡片' : '已删除页面',
              trailing: state.loading
                  ? DaLoadingStatus(
                      '正在更新…',
                      style: da.uiTextStyle(fontSize: 12, color: da.fgMuted),
                    )
                  : null,
              children: <Widget>[
                for (final item in state.items)
                  SettingsRow(
                    leading: Icon(
                      isCaptures ? LucideIcons.inbox : LucideIcons.fileText,
                      size: 16,
                      color: da.fgMuted,
                    ),
                    title: _itemTitle(item, isCaptures: isCaptures),
                    description: _itemTime(item).isEmpty
                        ? null
                        : _itemTime(item),
                    trailing: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.end,
                      children: <Widget>[
                        ShadButton.outline(
                          key: ValueKey('trash-restore-${item['id']}'),
                          size: ShadButtonSize.sm,
                          enabled: !acting && !state.loading,
                          onPressed: acting || state.loading
                              ? null
                              : () => restore(item, isCaptures: isCaptures),
                          leading: const Icon(LucideIcons.rotateCcw, size: 13),
                          child: const Text('恢复'),
                        ),
                        ShadButton.ghost(
                          foregroundColor: da.danger,
                          hoverForegroundColor: da.danger,
                          hoverBackgroundColor: da.dangerTint,
                          key: ValueKey('trash-delete-${item['id']}'),
                          size: ShadButtonSize.sm,
                          enabled: !acting && !state.loading,
                          onPressed: acting || state.loading
                              ? null
                              : () => permanentDelete(
                                  item,
                                  isCaptures: isCaptures,
                                ),
                          leading: const Icon(LucideIcons.trash2, size: 13),
                          child: const Text('永久删除'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          if (hasMore && state.error == null)
            Align(
              alignment: Alignment.centerLeft,
              child: ShadButton.outline(
                size: ShadButtonSize.sm,
                enabled: !state.loading && !acting,
                onPressed: state.loading || acting
                    ? null
                    : () => load(append: true, forCaptures: isCaptures),
                child: DaBusyLabel(
                  busy: state.loading,
                  label: '加载更多',
                  busyLabel: '正在加载',
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ensureDaShadTheme(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SettingsSectionHeader(
            title: '回收站',
            description: captures
                ? '恢复后的卡片会回到收集箱，保留来源、标签与追记。'
                : '恢复后的页面位于工作区顶层，子页面不会重新挂回。已发布博客需单独撤回。',
            trailing: DaSegmentedControl<bool>(
              value: captures,
              enabled: !acting,
              fontSize: 12.5,
              itemPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 4.5,
              ),
              options: const [
                DaSegmentedOption(value: false, label: '页面'),
                DaSegmentedOption(value: true, label: '收集'),
              ],
              onChanged: select,
            ),
          ),
          DaAnimatedIndexedStack(
            index: captures ? 1 : 0,
            sizeToActive: true,
            children: <Widget>[
              _buildTabBody(context, isCaptures: false),
              _buildTabBody(context, isCaptures: true),
            ],
          ),
        ],
      ),
    );
  }
}
