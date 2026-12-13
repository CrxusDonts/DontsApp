import 'dart:typed_data';

// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../data/asset_service.dart';
import '../../platform/editor_view.dart';
import '../../ui/core/ui_core.dart';
import 'agent_status_tag.dart';
import 'agent_proposal_inline_diff.dart';
import 'agent_soft_theme.dart';
import '../documents/document_version_comparison.dart';
import 'agent_proposal_artifact_report.dart';
import 'agent_proposal_review_helpers.dart';
import 'agent_protocol.dart';

class AgentProposalReviewArtifactsTray extends StatelessWidget {
  const AgentProposalReviewArtifactsTray({
    super.key,
    required this.request,
    required this.reports,
    required this.proposalStatus,
    required this.assets,
    required this.verifiedAssetBytes,
    required this.expanded,
    required this.hasArtifactFailures,
    required this.onToggleExpanded,
    required this.onResourceFailure,
  });

  final int request;
  final List<Map<String, dynamic>> reports;
  final Object? proposalStatus;
  final AssetService assets;
  final Map<String, Uint8List> verifiedAssetBytes;
  final bool expanded;
  final bool hasArtifactFailures;
  final VoidCallback onToggleExpanded;
  final void Function(String key, bool failed) onResourceFailure;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final hasBlocking =
        reports.any(artifactReportHasBlockingAlert) || hasArtifactFailures;
    final kindsSummary = {
      for (final r in reports)
        switch (r['kind']) {
          'drawio' => 'Draw.io',
          'mermaid' => 'Mermaid',
          'html' => 'HTML 作品',
          _ => '作品',
        },
    }.join(' · ');

    return Container(
      decoration: BoxDecoration(
        color: da.well.withValues(alpha: 0.35),
        border: Border(top: BorderSide(color: da.hairline, width: 0.5)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: expanded,
            child: InkWell(
              onTap: onToggleExpanded,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.layers,
                      size: 13.5,
                      color: hasBlocking ? da.warning : da.fgMuted,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '附带作品 (${reports.length})',
                      style: da.uiTextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: da.fg,
                      ),
                    ),
                    if (kindsSummary.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          kindsSummary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: da.uiTextStyle(
                            fontSize: 11.5,
                            color: da.fgFaint,
                          ),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    AgentStatusTag(
                      label: hasBlocking
                          ? '需处理'
                          : proposalStatus == 'applied'
                          ? '已附带'
                          : '全部就绪',
                      tone: hasBlocking
                          ? DaStatusTone.warning
                          : proposalStatus == 'applied'
                          ? DaStatusTone.neutral
                          : DaStatusTone.success,
                      showDot: hasBlocking || proposalStatus == 'pending',
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      expanded
                          ? LucideIcons.chevronDown
                          : LucideIcons.chevronUp,
                      size: 14,
                      color: da.fgMuted,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
                itemCount: reports.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, index) {
                  final report = reports[index];
                  return AgentProposalArtifactReport(
                    key: ValueKey((
                      request,
                      report['artifactId'],
                      report['artifactVersion'],
                    )),
                    report: report,
                    assets: assets,
                    index: reports.length > 1 ? index + 1 : null,
                    proposalStatus: proposalStatus,
                    cachedPages: verifiedAssetBytes,
                    onResourceFailure: onResourceFailure,
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class AgentProposalReviewPreview extends StatelessWidget {
  const AgentProposalReviewPreview({
    super.key,
    required this.proposalId,
    required this.digest,
    required this.previewAttempt,
    required this.detail,
    required this.native,
    required this.diagramBlockId,
    required this.onAvailabilityChanged,
  });

  final String proposalId;
  final Object? digest;
  final int previewAttempt;
  final Map<String, dynamic> detail;
  final Map<String, dynamic>? native;
  final String? diagramBlockId;
  final ValueChanged<bool> onAvailabilityChanged;

  @override
  Widget build(BuildContext context) {
    if (native != null) {
      return AgentProposalReadOnlyEditor(
        proposalId: proposalId,
        digest: digest,
        previewAttempt: previewAttempt,
        document: native!,
        candidate: true,
        onAvailabilityChanged: onAvailabilityChanged,
      );
    }
    if (diagramBlockId != null) {
      return const DaEmptyState(
        icon: LucideIcons.circleAlert,
        title: '无法读取候选图表',
        description: '请重新生成提案后再预览。',
      );
    }
    return ListView(
      padding: const EdgeInsets.all(14),
      children: <Widget>[
        if (detail['afterContent'] != null)
          const DaBanner(
            message: '完整正文无法显示，请重新生成提案后再确认。',
            tone: DaStatusTone.warning,
            margin: EdgeInsets.only(bottom: 8),
            rounded: true,
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          ),
        SelectableText('${detail['afterMarkdown'] ?? ''}'),
        for (final warning in agentList(detail['warnings']))
          if (warning['desc'] case final String message)
            DaBanner(
              message: message,
              tone: DaStatusTone.warning,
              margin: const EdgeInsets.only(top: 8),
              rounded: true,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            ),
      ],
    );
  }
}

class AgentProposalReadOnlyEditor extends StatelessWidget {
  const AgentProposalReadOnlyEditor({
    super.key,
    required this.proposalId,
    required this.digest,
    required this.previewAttempt,
    required this.document,
    required this.candidate,
    this.onAvailabilityChanged,
  });

  final String proposalId;
  final Object? digest;
  final int previewAttempt;
  final Map<String, dynamic> document;
  final bool candidate;
  final ValueChanged<bool>? onAvailabilityChanged;

  @override
  Widget build(BuildContext context) => EditorView(
    key: ValueKey((proposalId, digest, previewAttempt, candidate)),
    documentId: '$proposalId:$digest:${candidate ? 'after' : 'before'}',
    content: document,
    readOnly: true,
    onChanged: (_) {},
    onAvailabilityChanged: !candidate ? null : onAvailabilityChanged,
  );
}

class AgentProposalReviewMcpActionView extends StatelessWidget {
  const AgentProposalReviewMcpActionView({
    super.key,
    required this.detail,
    required this.receipt,
  });

  final Map<String, dynamic> detail;
  final Map<String, dynamic> receipt;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final result = agentMap(receipt['externalResult']);
    final text = result['text'];
    final structured = result['structuredContent'];
    final mcpAction = detail['mcpAction'] is Map
        ? agentMap(detail['mcpAction'])
        : null;
    final connectionName = daNonEmptyString(mcpAction?['connectionName']) ?? '';
    final toolName = daNonEmptyString(mcpAction?['tool']) ?? '';
    final riskCode = daNonEmptyString(mcpAction?['risk']) ?? '';
    final structuredArgs = mcpAction?['arguments'];
    final hasStructuredAction =
        mcpAction != null &&
        (connectionName.isNotEmpty ||
            toolName.isNotEmpty ||
            riskCode.isNotEmpty ||
            (structuredArgs is Map && structuredArgs.isNotEmpty));

    final ({String label, DaStatusTone tone})? riskBadge = switch (riskCode) {
      'write' => (label: '写入操作', tone: DaStatusTone.warning),
      'destructive' ||
      'delete' ||
      'high' => (label: '高风险操作', tone: DaStatusTone.danger),
      'read' || 'low' => (label: '只读操作', tone: DaStatusTone.neutral),
      '' => null,
      _ => (label: riskCode, tone: DaStatusTone.warning),
    };

    String? formattedArgs;
    if (hasStructuredAction) {
      if (structuredArgs is Map && structuredArgs.isNotEmpty) {
        formattedArgs = daFormatPrettyJson(structuredArgs);
      }
    } else if (detail['afterMarkdown'] case final String rawArgs
        when rawArgs.trim().isNotEmpty) {
      formattedArgs = rawArgs;
    }

    final serviceLabel = hasStructuredAction
        ? [
            if (connectionName.isNotEmpty) connectionName,
            if (toolName.isNotEmpty) toolName,
          ].join(' · ')
        : (detail['beforeTitle'] as String?);
    final legacyRiskText = !hasStructuredAction
        ? (detail['beforeMarkdown'] as String?)
        : null;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (serviceLabel != null && serviceLabel.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SelectableText(
                '执行操作 · $serviceLabel',
                style: da.uiTextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: da.fg,
                ),
              ),
              if (riskBadge != null)
                AgentStatusTag(label: riskBadge.label, tone: riskBadge.tone),
            ],
          ),
        if (legacyRiskText != null && legacyRiskText.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            legacyRiskText,
            style: da.uiTextStyle(fontSize: 12.5, color: da.fgMuted),
          ),
        ],
        if (formattedArgs != null) ...[
          const SizedBox(height: 10),
          Text(
            '待批准的参数',
            style: da.uiTextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: da.fgMuted,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: da.well.withValues(alpha: 0.45),
              borderRadius: da.borderRadiusTile,
              border: Border.all(color: da.hairline, width: 0.5),
            ),
            child: SelectableText(
              formattedArgs,
              style: da.monoTextStyle(fontSize: 12, height: 1.5, color: da.fg),
            ),
          ),
        ],
        if (result.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            '服务返回',
            style: da.uiTextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: da.fgMuted,
            ),
          ),
          const SizedBox(height: 6),
          if (text is List)
            for (final block in text.whereType<String>()) SelectableText(block),
          if (structured != null)
            SelectableText(daFormatPrettyJson(structured)),
          for (final resource in agentList(result['resources']))
            if (resource['uri'] case final String uri)
              SelectableText(
                '${resource['title'] ?? resource['name'] ?? ''} · $uri',
              ),
        ],
      ],
    );
  }
}

class AgentProposalReviewDifferenceView extends StatelessWidget {
  const AgentProposalReviewDifferenceView({
    super.key,
    required this.detail,
    required this.cachedBlockChanges,
  });

  final Map<String, dynamic> detail;
  final List<VersionBlockChange>? cachedBlockChanges;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final before = extractProposalEditorDoc(detail['beforeContent']);
    final after = extractProposalEditorDoc(detail['afterContent']);
    final changes = before == null || after == null ? null : cachedBlockChanges;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: <Widget>[
        if (detail['beforeTitle'] != detail['afterTitle'])
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(16),
            decoration: da.agentPanel(),
            child: SelectableText.rich(
              TextSpan(
                style: da.uiTextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: da.ink,
                ),
                children: [
                  TextSpan(
                    text: '${detail['beforeTitle'] ?? ''}',
                    style: TextStyle(
                      color: da.danger,
                      backgroundColor: da.dangerTint,
                      decoration: TextDecoration.lineThrough,
                      decorationColor: da.danger,
                    ),
                  ),
                  const TextSpan(text: ' → '),
                  TextSpan(
                    text: '${detail['afterTitle'] ?? ''}',
                    style: TextStyle(
                      color: da.success,
                      backgroundColor: da.successTint,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (changes == null)
          AgentProposalInlineDiff(
            label: '正文',
            before: '${detail['beforeMarkdown'] ?? ''}',
            after: '${detail['afterMarkdown'] ?? ''}',
          )
        else if (changes.isEmpty)
          const DaEmptyState(icon: LucideIcons.check, title: '正文没有变化')
        else
          for (final change in changes) AgentProposalInlineDiff.block(change),
      ],
    );
  }
}
