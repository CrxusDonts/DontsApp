// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_status_tag.dart';
import 'agent_inline_ref.dart';
import 'agent_mobile_layout.dart';
import 'agent_protocol.dart';
import 'agent_task_deliveries_model.dart';
import 'agent_timeline_read.dart';
import 'agent_ui_kit.dart';

export 'agent_task_deliveries_model.dart';

class AgentTaskDeliveryEntries extends StatefulWidget {
  const AgentTaskDeliveryEntries({
    super.key,
    required this.deliveries,
    required this.onOpenWorkspaceOutput,
    this.onOpenWorkRef,
    this.onModifyOutput,
  });

  final AgentTaskDeliveries deliveries;
  final ValueChanged<Map<String, dynamic>> onOpenWorkspaceOutput;
  final ValueChanged<Map<String, dynamic>>? onOpenWorkRef, onModifyOutput;

  @override
  State<AgentTaskDeliveryEntries> createState() =>
      _AgentTaskDeliveryEntriesState();
}

class _AgentTaskDeliveryEntriesState extends State<AgentTaskDeliveryEntries> {
  bool _expanded = false;

  VoidCallback? _openHandlerFor(AgentTaskFile file) {
    final output = file.output;
    final id = output?['id'];
    final ref = file.ref;
    if (id is String) return () => widget.onOpenWorkspaceOutput(output!);
    if (ref != null && widget.onOpenWorkRef != null) {
      return () => widget.onOpenWorkRef!(ref);
    }
    return null;
  }

  Key _keyFor(AgentTaskFile file) {
    final id = file.output?['id'];
    if (id is String) return ValueKey('agent-artifact-card-$id');
    final ref = file.ref ?? const <String, dynamic>{};
    return ValueKey((agentWorkRefKey(ref), ref['sha256']));
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final group = widget.deliveries;
    final primaryCards = <AgentTaskFile>[?group.primaryFile, ...group.files];
    final paths = <String>{};
    final repeated = <String>{};
    String pathOf(AgentTaskFile file) =>
        (file.output ?? file.ref)?['relativePath'] as String? ?? file.name;
    for (final file in primaryCards.followedBy(group.secondaryFiles)) {
      final path = pathOf(file);
      if (!paths.add(path)) repeated.add(path);
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < group.workRefs.length; i++)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: _DeliveryRefEntryCard(
                  delivery: group.workRefs[i],
                  onTap: widget.onOpenWorkRef == null
                      ? null
                      : () => widget.onOpenWorkRef!(
                          agentMap(group.workRefs[i]['ref']),
                        ),
                ),
              ),
            ),
          for (var i = 0; i < primaryCards.length; i++)
            Padding(
              padding: EdgeInsets.only(
                top: i == 0 && group.workRefs.isEmpty ? 0 : 6,
              ),
              child: _ArtifactEntryCard(
                cardKey: _keyFor(primaryCards[i]),
                file: primaryCards[i],
                showVersion: repeated.contains(pathOf(primaryCards[i])),
                onTap: _openHandlerFor(primaryCards[i]),
              ),
            ),
          if (group.secondaryFiles.isNotEmpty) ...<Widget>[
            Padding(
              padding: EdgeInsets.only(
                top: primaryCards.isEmpty && group.workRefs.isEmpty ? 0 : 6,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Semantics(
                  button: true,
                  expanded: _expanded,
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    child: InkWell(
                      key: const ValueKey('agent-secondary-files-toggle'),
                      borderRadius: BorderRadius.circular(6),
                      onTap: () {
                        const AgentTimelineRead().dispatch(context);
                        setState(() => _expanded = !_expanded);
                      },
                      child: Container(
                        constraints: BoxConstraints(
                          minHeight: agentUsesTouchUi(context) ? 44 : 0,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              LucideIcons.folderOpen,
                              size: 13,
                              color: da.fgMuted,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '工作区文件 (${group.secondaryFiles.length})',
                              style: da.uiTextStyle(
                                fontSize: 12,
                                color: da.fgMuted,
                              ),
                            ),
                            const SizedBox(width: 3),
                            AnimatedRotation(
                              turns: _expanded ? 0.25 : 0,
                              duration: DaMotion.viewOf(context),
                              curve: DaMotion.curve,
                              child: Icon(
                                LucideIcons.chevronRight,
                                size: 12,
                                color: da.ink2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            DaAnimatedDisclosure(
              expanded: _expanded,
              child: !_expanded
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(top: 2, left: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          for (final file in group.secondaryFiles)
                            _SecondaryFileRow(
                              rowKey: _keyFor(file),
                              file: file,
                              onTap: _openHandlerFor(file),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ArtifactEntryCard extends StatefulWidget {
  const _ArtifactEntryCard({
    required this.cardKey,
    required this.file,
    required this.showVersion,
    required this.onTap,
  });

  final Key cardKey;
  final AgentTaskFile file;
  final bool showVersion;
  final VoidCallback? onTap;

  @override
  State<_ArtifactEntryCard> createState() => _ArtifactEntryCardState();
}

class _ArtifactEntryCardState extends State<_ArtifactEntryCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final file = widget.file;
    final type = agentArtifactTypeMeta(
      fileName: file.name,
      contentType: file.output?['contentType'] as String?,
    );
    final subtitle = [
      if (widget.showVersion && file.version != null) 'v${file.version}',
      type.typeLabel,
      if (file.status == 'draft') '草稿',
    ].join(' · ');
    final interactive = widget.onTap != null;
    final radius = da.borderRadiusTile;

    return MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: interactive ? (_) => setState(() => _hovered = true) : null,
      onExit: interactive ? (_) => setState(() => _hovered = false) : null,
      child: AnimatedContainer(
        duration: DaMotion.fastOf(context),
        decoration: da.agentPanel().copyWith(
          color: _hovered && interactive ? da.well : da.surface,
          borderRadius: radius,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: widget.cardKey,
            borderRadius: radius,
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wideEnough = constraints.maxWidth >= 96;
                  return Row(
                    children: <Widget>[
                      if (wideEnough) ...<Widget>[
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: da.well,
                            borderRadius: da.borderRadiusRibbon,
                          ),
                          alignment: Alignment.center,
                          child: Icon(type.icon, size: 15, color: da.ink2),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              file.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: da.uiTextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: da.fg,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: da.uiTextStyle(
                                fontSize: 11.5,
                                color: da.fgMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (interactive && wideEnough) ...<Widget>[
                        const SizedBox(width: 8),
                        Icon(
                          LucideIcons.chevronRight,
                          size: 14,
                          color: _hovered ? da.fg : da.fgFaint,
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SecondaryFileRow extends StatefulWidget {
  const _SecondaryFileRow({
    required this.rowKey,
    required this.file,
    required this.onTap,
  });

  final Key rowKey;
  final AgentTaskFile file;
  final VoidCallback? onTap;

  @override
  State<_SecondaryFileRow> createState() => _SecondaryFileRowState();
}

class _SecondaryFileRowState extends State<_SecondaryFileRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final file = widget.file;
    final type = agentArtifactTypeMeta(
      fileName: file.name,
      contentType: file.output?['contentType'] as String?,
    );
    final interactive = widget.onTap != null;
    final radius = BorderRadius.circular(6);

    return MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: interactive ? (_) => setState(() => _hovered = true) : null,
      onExit: interactive ? (_) => setState(() => _hovered = false) : null,
      child: Material(
        color: _hovered && interactive ? da.well : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          key: widget.rowKey,
          borderRadius: radius,
          onTap: widget.onTap,
          child: Container(
            constraints: BoxConstraints(
              minHeight: agentUsesTouchUi(context) ? 44 : 0,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            child: Row(
              children: <Widget>[
                Icon(type.icon, size: 13, color: da.fgMuted),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    file.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: da.uiTextStyle(fontSize: 12.5, color: da.fgMuted),
                  ),
                ),
                if (file.status == 'draft')
                  const AgentStatusTag(label: '草稿', tone: DaStatusTone.warning),
                if (file.version case final version?) ...[
                  const SizedBox(width: 6),
                  Text(
                    'v$version',
                    style: da.monoTextStyle(fontSize: 11, color: da.ink2),
                  ),
                  const SizedBox(width: 4),
                ],
                if (interactive)
                  Icon(
                    LucideIcons.chevronRight,
                    size: 12,
                    color: _hovered ? da.fgMuted : da.fgFaint,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AgentTaskDeliveryGap extends StatelessWidget {
  const AgentTaskDeliveryGap({
    super.key,
    required this.deliveries,
    required this.onResumeTask,
  });

  final AgentTaskDeliveries deliveries;
  final VoidCallback onResumeTask;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return DaBanner(
      message: deliveries.gapMessage!,
      tone: deliveries.gapIsDanger ? DaStatusTone.danger : DaStatusTone.warning,
      margin: const EdgeInsets.only(top: 10),
      trailing: deliveries.canResume
          ? ShadButton.outline(
              size: ShadButtonSize.sm,
              onPressed: onResumeTask,
              leading: Icon(LucideIcons.play, size: 12, color: da.primary),
              child: const Text('继续'),
            )
          : null,
      rounded: true,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    );
  }
}

class _DeliveryRefEntryCard extends StatefulWidget {
  const _DeliveryRefEntryCard({required this.delivery, this.onTap});

  final Map<String, dynamic> delivery;
  final VoidCallback? onTap;

  @override
  State<_DeliveryRefEntryCard> createState() => _DeliveryRefEntryCardState();
}

class _DeliveryRefEntryCardState extends State<_DeliveryRefEntryCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final delivery = widget.delivery;
    final ref = agentMap(delivery['ref']);
    final status = delivery['status'];
    final statusMeta = status == 'delivered'
        ? null
        : agentDeliveryStatusMeta(status);
    final label = '${delivery['label'] ?? '交付结果'}';
    final icon = switch (ref['refType']) {
      'document' => LucideIcons.fileText,
      'material' => LucideIcons.bookOpen,
      'capture' => LucideIcons.inbox,
      'output' => LucideIcons.fileOutput,
      _ => LucideIcons.checkCircle2,
    };
    final interactive = widget.onTap != null;
    final chip = AnimatedContainer(
      key: delivery['deliveryId'] is String
          ? ValueKey('agent-delivery-ref-${delivery['deliveryId']}')
          : null,
      duration: DaMotion.fastOf(context),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: da.agentPanel().copyWith(
        color: _hovered && interactive ? da.well : da.surface,
        borderRadius: da.borderRadiusFull,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 14, color: da.primary),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: da.uiTextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: da.fg,
              ),
            ),
          ),
          if (statusMeta != null) ...<Widget>[
            const SizedBox(width: 6),
            AgentStatusTag(
              label: statusMeta.label,
              tone: statusMeta.tone,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
            ),
          ],
          if (interactive) ...<Widget>[
            const SizedBox(width: 5),
            Icon(
              LucideIcons.chevronRight,
              size: 13,
              color: _hovered ? da.fg : da.fgFaint,
            ),
          ],
        ],
      ),
    );
    if (!interactive) return chip;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: Colors.transparent,
        borderRadius: da.borderRadiusFull,
        child: InkWell(
          borderRadius: da.borderRadiusFull,
          onTap: widget.onTap,
          child: chip,
        ),
      ),
    );
  }
}
