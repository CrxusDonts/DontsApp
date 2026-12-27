import 'dart:async';
import 'dart:ffi' show Abi;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../../app/workspace_shell.dart';
import '../../../platform/window_chrome.dart';
import '../../../ui/core/ui_core.dart';
import '../agent_conversation_list.dart';
import '../agent_interactive_card.dart';
import '../agent_interactive_model.dart';
import '../agent_protocol.dart';
import '../agent_quick_menu.dart' show groupAgentConversations;
import '../agent_screen_main_column.dart';
import '../agent_thread_view.dart';
import '../agent_ui_kit.dart';
import 'local_agent_composer.dart';
import 'local_agent_controller.dart';
import 'local_agent_details.dart';
import 'local_agent_models.dart';
import 'local_agent_memory.dart';
import 'local_agent_thread.dart';

bool get supportsLocalAgent => Abi.current() == Abi.macosArm64;

/// This switches history collections. Existing conversations, their drafts
/// and any pending approvals never move between the two hosts.
class LocalAgentSwitcher extends StatelessWidget {
  const LocalAgentSwitcher({
    super.key,
    required this.controller,
    required this.local,
    required this.onChanged,
  });

  final LocalAgentController controller;
  final bool local;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    if (controller.closed) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => DaSegmentedControl<bool>(
          value: local,
          compact: true,
          expand: true,
          semanticLabel: '查看对话',
          options: [
            const DaSegmentedOption(
              value: false,
              label: '云端',
              icon: LucideIcons.cloud,
            ),
            DaSegmentedOption(
              value: true,
              label: '本机',
              icon: controller.awaitingApproval
                  ? LucideIcons.circleAlert
                  : LucideIcons.laptop,
            ),
          ],
          onChanged: (_) => onChanged(),
        ),
      ),
    );
  }
}

class LocalAgentScreen extends StatefulWidget {
  const LocalAgentScreen({
    super.key,
    required this.controller,
    required this.onCloud,
  });
  final LocalAgentController? controller;
  final VoidCallback onCloud;

  @override
  State<LocalAgentScreen> createState() => _LocalAgentScreenState();
}

class _LocalAgentScreenState extends State<LocalAgentScreen> {
  WorkspaceSidebarSlotController? _slot;
  final Object _owner = Object();

  @override
  void initState() {
    super.initState();
    // The cloud sidebar still listens to this controller until the route
    // replacement finishes. Its first notification must follow that frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.controller?.connect());
    });
  }

  Widget _sidebar() {
    final vm = widget.controller;
    if (vm == null || vm.closed) return const SizedBox.shrink();
    return AgentSoftTheme(
      child: _LocalHistory(
        key: ObjectKey(vm),
        controller: vm,
        onCloud: widget.onCloud,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final slot = WorkspaceSidebarSlotScope.maybeOf(context);
    if (slot == _slot) return;
    _slot?.unbind('/agent', _owner);
    _slot = slot;
    slot?.bind('/agent', _owner, builder: (_) => _sidebar());
  }

  @override
  void dispose() {
    _slot?.unbind('/agent', _owner);
    super.dispose();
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
    return AgentSoftTheme(
      child: AgentScreenSidebarFrame(
        usesShellSidebar: _slot != null,
        unifiedSidebar: false,
        sidebarVisible: true,
        narrow: false,
        standalone: true,
        preferences: null,
        sidebar: _sidebar(),
        content: Material(
          color: context.da.canvas,
          child: ListenableBuilder(
            listenable: vm,
            builder: (context, _) => _LocalWorkspace(controller: vm),
          ),
        ),
      ),
    );
  }
}

class _LocalHistory extends StatefulWidget {
  const _LocalHistory({
    super.key,
    required this.controller,
    required this.onCloud,
  });
  final LocalAgentController controller;
  final VoidCallback onCloud;
  @override
  State<_LocalHistory> createState() => _LocalHistoryState();
}

class _LocalHistoryState extends State<_LocalHistory> {
  final _search = TextEditingController();
  // Seed once, after list recovery. A task can span midnight, and a manual
  // collapse must survive subsequent progress events.
  late final _expanded = <String>{
    '今天',
    for (final group in groupAgentConversations(
      vm.conversations.where((c) => c['attention'] != null).toList(),
      DateTime.now(),
    ))
      group.label,
  };
  final _collapsed = <String>{};
  LocalAgentController get vm => widget.controller;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _delete(String id, String title) async {
    if (!vm.available) return;
    final confirmed = await whileLocalAgentOpen<bool>(
      vm,
      (track) => confirmDeleteAgentConversationDialog(
        context,
        title: title,
        onOpen: track,
      ),
    );
    if (mounted && confirmed == true && vm.available) await vm.delete(id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: vm,
    builder: (context, _) => vm.closed
        ? const SizedBox.shrink()
        : AgentConversationList(
            header: LocalAgentSwitcher(
              controller: vm,
              local: true,
              onChanged: widget.onCloud,
            ),
            conversations: vm.conversations,
            selectedId: vm.current.id,
            loading: !vm.ready && vm.busy,
            touchMode: false,
            searchController: _search,
            expandedGroups: vm.ready ? _expanded : const {'今天'},
            collapsedSearchGroups: _collapsed,
            onSearchChanged: (_) => setState(_collapsed.clear),
            onToggleGroup: (label) => setState(() {
              final groups = _search.text.isEmpty ? _expanded : _collapsed;
              if (!groups.add(label)) groups.remove(label);
            }),
            onCreateConversation: vm.newConversation,
            onSelectConversation: vm.select,
            onLocateAttention: (id, _) => unawaited(vm.select(id)),
            onDeleteConversation: (id, data) =>
                unawaited(_delete(id, data['title'] as String)),
          ),
  );
}

class _LocalWorkspace extends StatelessWidget {
  const _LocalWorkspace({required this.controller});
  final LocalAgentController controller;

  @override
  Widget build(BuildContext context) {
    final vm = controller;
    if (vm.closed) return const SizedBox.shrink();
    final thread = vm.current;
    final da = context.da;
    final collapsed = WorkspaceSidebarChromeScope.isCollapsedOf(context);
    final connecting = !vm.ready && (vm.busy || vm.error == null);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              if (collapsed) ...[
                const MacTrafficLightSpacer(),
                const SizedBox(width: 40),
              ],
              Icon(LucideIcons.laptop, size: 16, color: da.fgMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '本机对话',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: da.uiTextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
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
              AgentSoftIconButton(
                tooltip: '本机记忆',
                icon: LucideIcons.brain,
                onPressed: vm.available
                    ? () => showLocalMemory(context, vm)
                    : null,
              ),
              AgentSoftIconButton(
                tooltip: '本机模型',
                icon: LucideIcons.settings2,
                onPressed: vm.busy
                    ? null
                    : () => showLocalAgentModels(context, vm),
              ),
              AgentSoftIconButton(
                tooltip: '新建本机对话',
                icon: LucideIcons.squarePen,
                onPressed: vm.available ? vm.newConversation : null,
              ),
            ],
          ),
        ),
        if (vm.error case final failure?)
          DaBanner(
            message: failure.message,
            onDismiss: vm.ready ? vm.dismiss : null,
            trailing: vm.ready
                ? null
                : TextButton(
                    onPressed: vm.busy ? null : vm.connect,
                    child: const Text('重新连接'),
                  ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              children: [
                Expanded(
                  child: thread.messages.isNotEmpty
                      ? NotificationListener<AgentInteractiveFollowUp>(
                          onNotification: (request) {
                            if (!vm.appendFollowUp(thread, request.text)) {
                              showDaToast(context, '当前暂时不能追问，请先处理正在运行或待发的消息。');
                            }
                            return true;
                          },
                          child: _messages(thread),
                        )
                      : Center(
                          child: SingleChildScrollView(
                            child: DaEmptyState(
                              icon: connecting ? null : LucideIcons.folderOpen,
                              iconWidget: connecting ? const DaSpinner() : null,
                              title: !vm.ready
                                  ? connecting
                                        ? '正在连接本机 Agent'
                                        : '本机 Agent 未连接'
                                  : thread.workspace == null
                                  ? '从本机开始'
                                  : '已选择本机项目',
                              description: !vm.ready
                                  ? '本机消息和待发内容不会转到云端。'
                                  : thread.workspace == null
                                  ? '可以直接提问，也可以选择项目目录。对话保存在这台 Mac，消息会发送给所选模型服务。'
                                  : '可以查找文件、梳理项目或修改内容。对话保存在这台 Mac，消息和读取的文件内容会发送给所选模型服务。',
                              action: vm.ready && vm.models.model == null
                                  ? OutlinedButton(
                                      onPressed: () =>
                                          showLocalAgentModels(context, vm),
                                      child: const Text('设置本机模型'),
                                    )
                                  : null,
                            ),
                          ),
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
                    // Every approval must start at the top of its own full preview.
                    key: ValueKey((thread.id, thread.approval?.id)),
                    primary: false,
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 18),
                    child: LocalAgentComposer(
                      key: ObjectKey(thread),
                      controller: vm,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _messages(LocalThread thread) => AgentThreadView(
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
      ],
    ),
    latestAnswerFooter: thread.latest == null
        ? null
        : LocalExecutionNote(controller: controller, report: thread.latest!),
    runBuilder: (_, _, answer, _) => answer ?? const SizedBox.shrink(),
    forkEnabled: false,
  );
}
