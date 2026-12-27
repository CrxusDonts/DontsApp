// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';

/// The blank conversation and its optional context-specific suggestions.
class AgentDraftStart extends StatelessWidget {
  const AgentDraftStart({
    super.key,
    required this.fill,
    this.showHeading = true,
    this.centered = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.document = false,
    this.project = false,
    this.capture = false,
    this.organize,
    this.organizing = false,
  });
  final ValueChanged<String> fill;
  final bool project, document, capture, organizing, showHeading, centered;
  final EdgeInsetsGeometry padding;
  final VoidCallback? organize;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final suggestions =
        <
          ({
            String label,
            IconData icon,
            VoidCallback? select,
            bool highlighted,
          })
        >[
          if (project) ...[
            (
              label: '了解项目',
              icon: LucideIcons.folderOpen,
              select: () => fill('请阅读项目说明和主要目录，概括用途、结构和入口。'),
              highlighted: true,
            ),
            (
              label: '查找文件',
              icon: LucideIcons.search,
              select: () => fill('请在项目中帮我找到这些内容所在的文件：'),
              highlighted: false,
            ),
            (
              label: '整理文档',
              icon: LucideIcons.fileText,
              select: () => fill('请查看项目文档，列出需要补充或更新的地方。'),
              highlighted: false,
            ),
          ] else if (capture && organize != null)
            (
              label: '按卡片生成文章',
              icon: LucideIcons.inbox,
              select: organizing ? null : organize,
              highlighted: true,
            )
          else if (document)
            (
              label: '概括这篇文章',
              icon: LucideIcons.fileText,
              select: () => fill('请概括这篇文章的主要观点。'),
              highlighted: true,
            )
          else ...<
            ({
              String label,
              IconData icon,
              VoidCallback? select,
              bool highlighted,
            })
          >[
            (
              label: '记成收集卡片',
              icon: LucideIcons.sparkles,
              select: () => fill('请帮我把下面内容整理并保存为一条收集卡片：'),
              highlighted: true,
            ),
            (
              label: '整理收集箱',
              icon: LucideIcons.inbox,
              select: () => fill('请整理最近的收集条目，并列出建议归档的主题。'),
              highlighted: false,
            ),
          ],
          if (!project)
            (
              label: '检索知识库',
              icon: LucideIcons.search,
              select: () => fill('请在知识库查找与以下问题相关的依据：'),
              highlighted: false,
            ),
          if (!project)
            (
              label: '起草笔记',
              icon: LucideIcons.filePenLine,
              select: () => fill('请结合我的知识库，起草一篇结构清晰的主题笔记：'),
              highlighted: false,
            ),
        ];
    final touch = isTouchMobileDevice(context);
    final actions = <Widget>[
      for (final item in suggestions)
        TextButton.icon(
          onPressed: item.select,
          icon: Icon(item.icon, size: 14),
          label: Text(item.label),
          style: TextButton.styleFrom(
            foregroundColor: item.highlighted ? da.accentFg : da.ink2,
            backgroundColor: item.highlighted ? da.accentSoft : da.well,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            visualDensity: VisualDensity.standard,
            minimumSize: Size(0, daControlExtent(context, 32)),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: da.uiTextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
    ];
    final chips = touch
        ? DaHorizontalStrip(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: padding,
              child: Row(spacing: 8, children: actions),
            ),
          )
        : Padding(
            padding: padding,
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: actions,
            ),
          );
    if (!centered && !showHeading) return chips;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(vertical: showHeading ? 24 : 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showHeading)
              Semantics(
                header: true,
                child: Text(
                  '新对话',
                  style: da.uiTextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w500,
                    height: 1.2,
                    color: da.ink,
                  ),
                ),
              ),
            if (showHeading) const SizedBox(height: 16),
            chips,
          ],
        ),
      ),
    );
  }
}
