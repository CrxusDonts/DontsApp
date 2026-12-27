// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'document_share_api.dart';

class BlogShareRow extends StatelessWidget {
  const BlogShareRow({
    super.key,
    required this.item,
    required this.busy,
    required this.copied,
    required this.onOpenDocument,
    required this.onCopy,
    required this.onOpenLink,
    required this.onToggle,
    required this.onManage,
    required this.onDelete,
  });

  final DocumentShareItem item;
  final bool busy, copied;
  final VoidCallback? onOpenDocument;
  final VoidCallback onCopy, onOpenLink, onToggle, onManage, onDelete;

  (String, DaStatusTone) get _status {
    if (!item.documentActive) return ('原文档在回收站', DaStatusTone.neutral);
    if (item.expired) return ('已过期', DaStatusTone.warning);
    if (item.enabled) return ('分享中', DaStatusTone.success);
    return ('已关闭', DaStatusTone.neutral);
  }

  String get _expiration {
    if (!item.documentActive) return '恢复原文后可管理分享';
    if (item.expiresAt == null) {
      return item.isAccessible ? '永久有效' : '未设置到期时间';
    }
    final date = daFormatChineseDateTime(item.expiresAt);
    if (item.expired) return '$date 已过期';
    return '到期时间 $date';
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final title = item.documentTitle.trim().isEmpty
        ? '未命名页面'
        : item.documentTitle.trim();
    final (label, tone) = _status;
    final preview = item.token.length > 10
        ? '/s/${item.token.substring(0, 10)}…'
        : '/s/…';
    final titleText = Text(
      title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: da.uiTextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: item.documentActive ? da.ink : da.ink2,
      ),
    );
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              child: Tooltip(
                message: title,
                excludeFromSemantics: true,
                child: onOpenDocument == null
                    ? titleText
                    : Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          onTap: onOpenDocument,
                          borderRadius: da.borderRadiusTrack,
                          focusColor: da.accentSoft,
                          child: titleText,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 8),
            DaStatusPill(label: label, tone: tone),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            Text(
              preview,
              style: da.monoTextStyle(fontSize: 11.5, color: da.ink3),
            ),
            Text(
              _expiration,
              style: da.uiTextStyle(fontSize: 12, color: da.ink2),
            ),
          ],
        ),
      ],
    );
    final actions = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      runSpacing: 4,
      children: [
        if (item.isAccessible) ...[
          DaIconButton(
            tooltip: copied ? '已复制' : '复制分享链接',
            icon: copied ? LucideIcons.check : LucideIcons.copy,
            color: copied ? da.success : null,
            animateIcon: true,
            onPressed: busy ? null : onCopy,
          ),
          DaIconButton(
            tooltip: '在浏览器打开分享链接',
            icon: LucideIcons.externalLink,
            onPressed: busy ? null : onOpenLink,
          ),
        ],
        if (item.documentActive)
          ShadButton.outline(
            size: ShadButtonSize.sm,
            enabled: !busy,
            onPressed: busy ? null : onToggle,
            child: Text(
              item.expired
                  ? '重新设置'
                  : item.enabled
                  ? '关闭'
                  : '开启',
            ),
          ),
        if (!item.expired || !item.documentActive)
          DaIconButton(
            tooltip: '分享设置',
            icon: LucideIcons.settings2,
            onPressed: busy ? null : onManage,
          ),
        DaIconButton(
          tooltip: '删除分享链接',
          icon: LucideIcons.trash2,
          color: da.danger,
          onPressed: busy ? null : onDelete,
        ),
      ],
    );
    return DaGlassPanel(
      radius: da.radiusTile,
      padding: const EdgeInsets.all(14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 570 ||
              MediaQuery.textScalerOf(context).scale(14) > 17) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [identity, const SizedBox(height: 10), actions],
            );
          }
          return Row(
            children: [
              Expanded(child: identity),
              const SizedBox(width: 12),
              actions,
            ],
          );
        },
      ),
    );
  }
}
