// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_execution_place.dart';
import 'agent_soft_theme.dart';
import 'agent_protocol.dart';
import 'agent_status_tag.dart';

class AgentHomeMobileNewConversationPill extends StatelessWidget {
  const AgentHomeMobileNewConversationPill({
    super.key,
    required this.onPressed,
  });

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Semantics(
      button: true,
      label: '新对话',
      child: Tooltip(
        message: '新对话',
        child: Container(
          decoration: BoxDecoration(
            color: da.surface,
            borderRadius: da.borderRadiusControl,
            border: Border.all(color: da.hairline),
          ),
          height: 38,
          child: InkWell(
            borderRadius: da.borderRadiusControl,
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(LucideIcons.plus, size: 14, color: da.accentFg),
                  const SizedBox(width: 4),
                  Text(
                    '新对话',
                    style: da.uiTextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      height: 1.2,
                      color: da.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

int _priority(Map<String, dynamic> target) {
  if (target['kind'] == 'approval') return 0;
  return target['status'] == 'queued' ? 2 : 1;
}

Map<String, dynamic>? _target(List<Map<String, dynamic>> items) {
  Map<String, dynamic>? result;
  for (final item in items) {
    if (result == null || _priority(item) < _priority(result)) result = item;
  }
  return result;
}

int agentHomePriority(Map<String, dynamic> conversation) {
  final target = _target(agentList(conversation['attention']));
  return target == null ? 3 : _priority(target);
}

class AgentHomeAttentionPill extends StatelessWidget {
  const AgentHomeAttentionPill({
    super.key,
    required this.conversations,
    required this.onTapConversation,
    this.onLocateAttention,
  });

  final List<Map<String, dynamic>> conversations;
  final ValueChanged<String> onTapConversation;
  final void Function(String conversationId, Map<String, dynamic> target)?
  onLocateAttention;

  static ({
    String conversationId,
    Map<String, dynamic> target,
    int approvalCount,
    int totalCount,
    String summaryText,
  })?
  resolve(List<Map<String, dynamic>> conversations) {
    String? primaryConvId;
    Map<String, dynamic>? primaryTarget;
    String? primaryTitle;
    var approvalCount = 0;
    var totalCount = 0;
    var queuedCount = 0;

    for (final conv in conversations) {
      final convId = conv['id'];
      if (convId is! String || convId.isEmpty) continue;
      final items = agentList(conv['attention']);
      if (items.isEmpty) continue;
      totalCount += items.length;
      for (final item in items) {
        final isApproval = item['kind'] == 'approval';
        if (isApproval) approvalCount++;
        if (item['status'] == 'queued') queuedCount++;
        if (primaryTarget == null ||
            _priority(item) < _priority(primaryTarget)) {
          primaryConvId = convId;
          primaryTarget = item;
          final itemTitle = '${item['title'] ?? ''}'.trim();
          final convTitle = '${conv['title'] ?? ''}'.trim();
          primaryTitle = itemTitle.isNotEmpty
              ? itemTitle
              : (convTitle.isNotEmpty ? convTitle : '未命名对话');
        }
      }
    }

    if (primaryConvId == null || primaryTarget == null) return null;
    final prefix = approvalCount > 0
        ? '$approvalCount 条待确认提案'
        : queuedCount == totalCount
        ? '$queuedCount 项排队中任务'
        : '${totalCount - queuedCount} 项运行中任务';
    final summaryText = '$prefix · $primaryTitle';
    return (
      conversationId: primaryConvId,
      target: primaryTarget,
      approvalCount: approvalCount,
      totalCount: totalCount,
      summaryText: summaryText,
    );
  }

  @override
  Widget build(BuildContext context) {
    final resolved = resolve(conversations);
    if (resolved == null) return const SizedBox.shrink();
    final da = context.da;
    final hasApproval = resolved.approvalCount > 0;
    return Semantics(
      button: true,
      label: resolved.summaryText,
      child: Container(
        decoration: BoxDecoration(
          color: da.surface,
          borderRadius: da.borderRadiusControl,
          border: Border.all(color: da.hairline),
        ),
        key: const ValueKey('agent-home-attention-pill'),
        height: 44,
        child: InkWell(
          borderRadius: da.borderRadiusControl,
          onTap: () {
            if (onLocateAttention != null &&
                resolved.target['taskId'] is String) {
              onLocateAttention!(resolved.conversationId, resolved.target);
            } else {
              onTapConversation(resolved.conversationId);
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: <Widget>[
                DaBreathingDot(
                  color: hasApproval ? da.warning : da.accentFg,
                  size: 8,
                  breathing: !hasApproval,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    resolved.summaryText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: da.uiTextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: da.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(LucideIcons.arrowRight, size: 15, color: da.ink2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AgentHomeQuickResumePanel extends StatelessWidget {
  const AgentHomeQuickResumePanel({
    super.key,
    required this.conversations,
    required this.compact,
    required this.onConversation,
    this.loading = false,
    this.title,
    this.onViewAll,
    this.onLocateAttention,
  });

  final List<Map<String, dynamic>> conversations;
  final bool compact;
  final bool loading;
  final ValueChanged<String> onConversation;
  final String? title;
  final VoidCallback? onViewAll;
  final void Function(String, Map<String, dynamic>)? onLocateAttention;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return AgentSoftPanel(
      padding: EdgeInsets.only(top: title != null ? 8 : 4, bottom: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
              child: Row(
                children: <Widget>[
                  Semantics(
                    container: true,
                    header: true,
                    headingLevel: 2,
                    child: Text(
                      title!,
                      style: da.uiTextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: da.ink,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (onViewAll != null)
                    TextButton(
                      key: const ValueKey('agent-home-view-all'),
                      style: TextButton.styleFrom(
                        foregroundColor: da.ink2,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        minimumSize: const Size(0, 32),
                      ),
                      onPressed: onViewAll,
                      child: Text(
                        '全部',
                        style: da.uiTextStyle(fontSize: 13, color: da.ink2),
                      ),
                    ),
                ],
              ),
            ),
          if (conversations.isEmpty && loading)
            AgentHomeQuickResumeSkeleton(
              rowCount: compact ? 3 : 2,
              compact: compact,
              embedded: true,
            )
          else if (conversations.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Text(
                '还没有历史对话，直接在下方提问或选择起手式开始。',
                style: da.uiTextStyle(fontSize: 13.5, color: da.ink2),
              ),
            )
          else
            for (var i = 0; i < conversations.length; i++) ...<Widget>[
              AgentHomeQuickResumeRow(
                conversation: conversations[i],
                compact: compact,
                onOpen: onConversation,
                onLocateAttention: onLocateAttention,
              ),
              if (i < conversations.length - 1)
                Divider(
                  height: 0.5,
                  thickness: 0.5,
                  indent: compact ? 54 : 40,
                  color: da.hairline,
                ),
            ],
        ],
      ),
    );
  }
}

class AgentHomeQuickResumeSkeleton extends StatelessWidget {
  const AgentHomeQuickResumeSkeleton({
    super.key,
    required this.rowCount,
    required this.compact,
    this.embedded = false,
  });

  final int rowCount;
  final bool compact;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final rows = DaSkeleton(
      enabled: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < rowCount; i++) ...<Widget>[
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 14 : 18,
                vertical: compact ? 13 : 12,
              ),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: da.well,
                      borderRadius: da.borderRadiusFull,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      i.isEven ? '最近一次对话的标题占位文案长度示例' : '另一次对话的简短标题占位',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: da.uiTextStyle(fontSize: 13.5, color: da.ink),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '刚刚',
                    style: da.uiTextStyle(fontSize: 12, color: da.ink3),
                  ),
                ],
              ),
            ),
            if (i < rowCount - 1)
              Divider(
                height: 0.5,
                thickness: 0.5,
                indent: compact ? 14 : 18,
                endIndent: compact ? 14 : 18,
                color: da.hairline,
              ),
          ],
        ],
      ),
    );
    if (embedded) return rows;
    return AgentSoftPanel(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: rows,
    );
  }
}

class AgentHomeQuickResumeRow extends StatefulWidget {
  const AgentHomeQuickResumeRow({
    super.key,
    required this.conversation,
    required this.compact,
    required this.onOpen,
    this.onLocateAttention,
  });

  final Map<String, dynamic> conversation;
  final bool compact;
  final ValueChanged<String> onOpen;
  final void Function(String, Map<String, dynamic>)? onLocateAttention;

  @override
  State<AgentHomeQuickResumeRow> createState() =>
      _AgentHomeQuickResumeRowState();
}

class _AgentHomeQuickResumeRowState extends State<AgentHomeQuickResumeRow> {
  bool _hovered = false;

  String? _shortDate(DateTime? updated, DateTime now) {
    if (updated == null) return null;
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(updated.year, updated.month, updated.day);
    final diffDays = today.difference(day).inDays;
    if (diffDays == 0) {
      final diff = now.difference(updated);
      if (!diff.isNegative && diff.inMinutes < 1) return '刚刚';
      if (!diff.isNegative && diff.inHours < 1) return '${diff.inMinutes}分钟前';
      if (!diff.isNegative && diff.inHours < 24) return '${diff.inHours}小时前';
      return '今天';
    }
    if (diffDays == 1) return '昨天';
    if (diffDays < 7) return '$diffDays天前';
    if (updated.year == now.year) return '${updated.month}/${updated.day}';
    return '${updated.year}/${updated.month}/${updated.day}';
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final title = '${widget.conversation['title'] ?? '未命名对话'}';
    final updated = DateTime.tryParse('${widget.conversation['updatedAt']}')
        ?.toLocal();
    final semanticDate = updated == null
        ? null
        : '${updated.year}/${updated.month}/${updated.day}';
    final displayDate = _shortDate(updated, DateTime.now());
    final attention = agentList(widget.conversation['attention']);
    final target = _target(attention);
    final hasApproval = target?['kind'] == 'approval';
    final detail = daNonEmptyString(target?['title']);
    void open() {
      final id = widget.conversation['id'] as String;
      if (target != null &&
          widget.onLocateAttention != null &&
          target['taskId'] is String) {
        widget.onLocateAttention!(id, target);
      } else {
        widget.onOpen(id);
      }
    }

    final hasAttention = attention.isNotEmpty;
    final place = AgentExecutionPlace.of(widget.conversation);
    final attentionLabel = hasApproval
        ? '待确认'
        : target?['status'] == 'resumable'
        ? '待恢复'
        : target?['status'] == 'queued'
        ? '排队中'
        : '执行中';

    final semanticParts = <String>[
      if (place != null) place.label,
      if (hasAttention) attentionLabel,
      if (detail != null && detail != title) detail,
      if (semanticDate != null) '更新时间 $semanticDate',
    ];

    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      label: title,
      value: semanticParts.isEmpty ? null : semanticParts.join(' · '),
      onTap: open,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          onTap: open,
          child: DaAnimatedSurface(
            duration: DaMotion.fadeFastOf(context),
            curve: DaMotion.tactileCurve,
            constraints: BoxConstraints(minHeight: widget.compact ? 52 : 0),
            padding: EdgeInsets.symmetric(
              horizontal: 16,
              vertical: widget.compact ? 10 : 11,
            ),
            decoration: BoxDecoration(
              color: !widget.compact && _hovered
                  ? da.hover
                  : Colors.transparent,
            ),
            child: Row(
              children: <Widget>[
                if (widget.compact) ...<Widget>[
                  SizedBox(
                    width: 28,
                    child: Center(
                      child: hasAttention
                          ? DaBreathingDot(
                              color: hasApproval ? da.warning : da.accentFg,
                              size: 8,
                              breathing: !hasApproval,
                            )
                          : Icon(
                              LucideIcons.messageSquare,
                              size: 16,
                              color: da.ink2,
                            ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ] else ...<Widget>[
                  if (place != null) ...[
                    AgentExecutionLabel(place, iconOnly: true),
                    if (hasAttention) const SizedBox(width: 7),
                  ],
                  if (hasAttention)
                    DaBreathingDot(
                      color: hasApproval ? da.warning : da.accentFg,
                      size: 7,
                      breathing: !hasApproval,
                    )
                  else if (place == null)
                    Icon(LucideIcons.history, size: 15, color: da.ink2),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: da.uiTextStyle(
                          fontSize: widget.compact ? 14 : 13.5,
                          fontWeight: hasAttention
                              ? FontWeight.w500
                              : FontWeight.w400,
                        ),
                      ),
                      if (detail != null && detail != title)
                        Text(
                          detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: da.uiTextStyle(fontSize: 12, color: da.ink2),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (hasAttention)
                  AgentStatusTag(
                    label: attentionLabel,
                    tone: hasApproval
                        ? DaStatusTone.warning
                        : DaStatusTone.primary,
                  )
                else if (displayDate != null)
                  Text(
                    displayDate,
                    style: da.tabularTextStyle(fontSize: 12.5, color: da.ink2),
                  ),
                if (!widget.compact) ...<Widget>[
                  const SizedBox(width: 6),
                  Icon(LucideIcons.chevronRight, size: 14, color: da.ink3),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
