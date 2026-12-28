import 'dart:async';
import 'dart:ffi' show Abi;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../../app/workspace_shell.dart';
import '../../../platform/window_chrome.dart';
import '../../../ui/core/ui_core.dart';
import '../agent_draft_start.dart';
import '../agent_execution_place.dart';
import '../agent_interactive_card.dart';
import '../agent_interactive_model.dart';
import '../agent_protocol.dart';
import '../agent_thread_view.dart';
import '../agent_ui_kit.dart';
import 'local_agent_composer.dart';
import 'local_agent_controller.dart';
import 'local_agent_details.dart';
import 'local_agent_execution.dart';
import 'local_agent_memory.dart';
import 'local_agent_thread.dart';

bool get supportsLocalAgent => Abi.current() == Abi.macosArm64;

/// The Mac content panel. AgentScreen owns navigation and the combined history.
class LocalAgentScreen extends StatefulWidget {
  const LocalAgentScreen({
    super.key,
    required this.controller,
    required this.onCloud,
    this.onOpenModels,
    this.buildHome,
    this.onCreateConversation,
  });

  final LocalAgentController? controller;
  final VoidCallback onCloud;
  final Future<void> Function()? onOpenModels;
  final Widget Function(
    Widget composer,
    Widget suggestions, {
    Widget? additionalAction,
  })?
  buildHome;
  final VoidCallback? onCreateConversation;

  @override
  State<LocalAgentScreen> createState() => _LocalAgentScreenState();
}

class _LocalAgentScreenState extends State<LocalAgentScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final local = widget.controller;
      if (mounted &&
          local != null &&
          !local.closed &&
          !local.ready &&
          local.error == null) {
        unawaited(local.connect());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.controller;
    if (vm == null || vm.closed) {
      return Material(
        color: context.da.canvas,
        child: DaEmptyState(
          icon: LucideIcons.laptop,
          title: '本机对话不可用',
          description: supportsLocalAgent
              ? '请在原来的 Mac 上登录后打开。'
              : '本机对话目前仅支持 Apple 芯片的 Mac。',
          action: TextButton(
            onPressed: widget.onCloud,
            child: const Text('查看云端对话'),
          ),
        ),
      );
    }
    return Material(
      color: context.da.canvas,
      child: ListenableBuilder(
        listenable: vm,
        builder: (context, _) =>
            vm.closed ? const SizedBox.shrink() : _panel(context, vm),
      ),
    );
  }

  Widget _panel(BuildContext context, LocalAgentController vm) {
    final da = context.da;
    final thread = vm.current;
    final fresh = !thread.bound && thread.messages.isEmpty;
    final memory = AgentSoftIconButton(
      tooltip: '本机记忆',
      icon: LucideIcons.brain,
      onPressed: vm.available ? () => showLocalMemory(context, vm) : null,
    );
    final composer = LocalAgentComposer(
      key: ObjectKey(thread),
      controller: vm,
      onOpenModels: widget.onOpenModels,
      executionPicker: fresh
          ? AgentExecutionPicker(
              place: AgentExecutionPlace.local,
              onChanged: (_) => widget.onCloud(),
            )
          : null,
    );
    final notice = vm.error == null
        ? null
        : DaBanner(
            message: vm.error!.message,
            onDismiss: vm.ready ? vm.dismiss : null,
            trailing: vm.ready
                ? null
                : TextButton(
                    onPressed: vm.busy ? null : vm.connect,
                    child: const Text('重新连接'),
                  ),
          );
    if (widget.buildHome case final home? when fresh) {
      return home(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [?notice, composer],
          ),
        ),
        thread.workspace != null
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AgentDraftStart(
                    showHeading: false,
                    project: true,
                    fill: (prompt) => vm.appendFollowUp(thread, prompt),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '对话保存在这台 Mac。消息和用到的文件内容会通过 DontsApp 服务端发给所选模型。',
                    style: da.uiTextStyle(fontSize: 12, color: da.fgMuted),
                    textAlign: TextAlign.center,
                  ),
                ],
              )
            : Text(
                !vm.ready && vm.error == null
                    ? '正在连接这台 Mac…'
                    : '对话保存在这台 Mac。消息和用到的文件内容会通过 DontsApp 服务端发给所选模型。',
                style: da.uiTextStyle(fontSize: 12, color: da.fgMuted),
                textAlign: TextAlign.center,
              ),
        additionalAction: memory,
      );
    }
    final title = agentConversationTitle({
      'id': thread.id,
    }, history: vm.conversations);
    return Column(
      children: [
        SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                if (WorkspaceSidebarChromeScope.isCollapsedOf(context)) ...[
                  const MacTrafficLightSpacer(),
                  const SizedBox(width: 40),
                ],
                Expanded(
                  child: AgentConversationHeading(
                    title: title,
                    place: AgentExecutionPlace.local,
                    onCreateElsewhere: !fresh && widget.buildHome != null
                        ? widget.onCloud
                        : null,
                  ),
                ),
                if (thread.persisted)
                  AgentSoftIconButton(
                    tooltip: '压缩上下文',
                    icon: LucideIcons.minimize2,
                    onPressed: vm.canCompact
                        ? () => compactLocalContext(context, vm)
                        : null,
                  ),
                if (thread.persisted)
                  AgentSoftIconButton(
                    tooltip: '本机执行记录',
                    icon: LucideIcons.history,
                    onPressed: vm.available
                        ? () => showLocalExecutionHistory(context, vm)
                        : null,
                  ),
                memory,
                AgentSoftIconButton(
                  tooltip: '新对话',
                  icon: LucideIcons.squarePen,
                  onPressed: vm.available
                      ? widget.onCreateConversation ?? vm.newConversation
                      : null,
                ),
              ],
            ),
          ),
        ),
        ?notice,
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              children: [
                Expanded(
                  child: NotificationListener<AgentInteractiveFollowUp>(
                    onNotification: (request) {
                      if (!vm.appendFollowUp(thread, request.text)) {
                        showDaToast(context, '当前暂时不能追问，请先处理正在运行或待发的消息。');
                      }
                      return true;
                    },
                    child: _messages(vm, thread),
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 800,
                    maxHeight:
                        constraints.maxHeight *
                        (thread.approval == null ? .58 : .76),
                  ),
                  child: SingleChildScrollView(
                    key: ValueKey((thread.id, thread.approval?.id)),
                    primary: false,
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 18),
                    child: composer,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _messages(LocalAgentController controller, LocalThread thread) {
    final activeOp =
        thread.running && !thread.suspended(thread.taskId)
        ? thread.operationId
        : null;
    final hasActiveAssistant =
        activeOp != null &&
        thread.messages.any((m) => !m.user && m.operationId == activeOp);
    final messagesByEntryId = <String, LocalMessage>{
      for (final message in thread.messages)
        if (!message.user) 'cmsg:${message.operationId}-assistant': message,
    };
    return AgentThreadView(
      key: ValueKey(thread.id),
      history: (
        prepended: thread.earlierMessageCount,
        load:
            thread.beforeOperationId != null &&
                controller.ready &&
                !thread.loadingEarlier &&
                !thread.historyFailed
            ? () => controller.loadEarlier(thread)
            : null,
        header: thread.beforeOperationId == null
            ? null
            : Center(
                child: TextButton(
                  key: const ValueKey('local-agent-earlier'),
                  onPressed: controller.ready && !thread.loadingEarlier
                      ? () => controller.loadEarlier(thread)
                      : null,
                  child: thread.loadingEarlier
                      ? const DaSpinner(size: 14)
                      : Text(thread.historyFailed ? '加载失败，重试' : '查看更早的消息'),
                ),
              ),
      ),
      snapshot: AgentSnapshot(
        {'id': thread.id},
        const [],
        thread.messages.length,
        messages: [
          for (final message in thread.messages)
            {
              'id':
                  '${message.operationId}-${message.user ? 'user' : 'assistant'}',
              'role': message.user ? 'user' : 'assistant',
              'content': message.user || message.completed
                  ? message.text
                  : splitAgentInteractiveAnswer(
                      message.text,
                      streaming: true,
                    ).markdown,
              '_localInteractive': !message.user && message.completed,
              '_localStreaming':
                  !message.user && thread.operationId == message.operationId,
            },
          if (activeOp != null && !hasActiveAssistant)
            {
              'id': '$activeOp-assistant',
              'role': 'assistant',
              'content': '',
              '_localInteractive': false,
              '_localStreaming': true,
            },
        ],
      ),
      assistantHeaderBuilder: (context, entryId) {
        final isActiveEntry =
            activeOp != null && entryId == 'cmsg:$activeOp-assistant';
        final message = messagesByEntryId[entryId];
        if (isActiveEntry) {
          return LocalTurnExecution(
            key: ValueKey('local-turn-exec-$activeOp'),
            controller: controller,
            thread: thread,
            active: true,
            hasAnswer: message?.text.trim().isNotEmpty ?? false,
          );
        }
        final report = message?.report;
        if (report == null || !report.hasTimeline) return null;
        return LocalTurnExecution(
          key: ValueKey('local-turn-exec-${report.operationId}'),
          controller: controller,
          thread: thread,
          active: false,
          hasAnswer: message?.text.trim().isNotEmpty ?? false,
          report: report,
        );
      },
      latestAnswerFooter: thread.latest == null
          ? null
          : LocalExecutionNote(controller: controller, report: thread.latest!),
      runBuilder: (_, _, answer, _) => answer ?? const SizedBox.shrink(),
      forkEnabled: false,
    );
  }
}
