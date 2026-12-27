import 'dart:math' as math;

// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';
import '../../data/api_client.dart';
import 'agent_approval_settings.dart';
import 'agent_budget_settings.dart';
import 'agent_connection_settings.dart';
import 'agent_execution_security_settings.dart';
import 'agent_memory_settings.dart';
import 'agent_model_settings.dart';
import 'agent_settings_section.dart';
import 'agent_skill_settings.dart';
import 'agent_ui_kit.dart';
import 'capture_grant_settings.dart';

enum AgentSettingsTab {
  skills('技能'),
  approval('审批模式'),
  models('模型'),
  memory('长期记忆'),
  connections('连接'),
  budget('执行限制'),
  executionSecurity('执行与安全'),
  capture('收集授权');

  const AgentSettingsTab(this.label);
  final String label;
}

class AgentSettings extends StatefulWidget {
  static const List<AgentSettingsTab> dialogTabs = <AgentSettingsTab>[
    AgentSettingsTab.skills,
    AgentSettingsTab.approval,
    AgentSettingsTab.models,
    AgentSettingsTab.memory,
    AgentSettingsTab.connections,
    AgentSettingsTab.budget,
    AgentSettingsTab.capture,
  ];

  const AgentSettings({
    super.key,
    required this.api,
    this.conversationId,
    this.inline = false,
    this.tabs = dialogTabs,
    this.initialTab,
    this.onOpenModels,
  });

  final ApiClient api;
  final String? conversationId;
  final bool inline;
  final List<AgentSettingsTab> tabs;
  final AgentSettingsTab? initialTab;
  final VoidCallback? onOpenModels;

  @override
  State<AgentSettings> createState() => _AgentSettingsState();
}

class _AgentSettingsState extends State<AgentSettings> {
  late final Map<AgentSettingsTab, AgentSettingsSection> sections;
  late AgentSettingsTab tab = _resolveInitialTab();

  AgentSettingsTab _resolveInitialTab() {
    final requested = widget.initialTab;
    if (requested != null && widget.tabs.contains(requested)) {
      return requested;
    }
    if ((requested == AgentSettingsTab.approval ||
            requested == AgentSettingsTab.budget) &&
        widget.tabs.contains(AgentSettingsTab.executionSecurity)) {
      return AgentSettingsTab.executionSecurity;
    }
    return widget.tabs.first;
  }

  AgentSettingsSection? get section => sections[tab];
  bool get loading => section?.loading ?? false;

  @override
  void initState() {
    super.initState();
    ApiClient api() => widget.api;
    final openModels =
        widget.onOpenModels ??
        (widget.tabs.contains(AgentSettingsTab.models)
            ? () => _select(AgentSettingsTab.models)
            : null);
    sections = {
      AgentSettingsTab.skills: AgentSkillSettings(api),
      AgentSettingsTab.approval: AgentApprovalSettings(api),
      AgentSettingsTab.models: AgentModelSettings(api),
      AgentSettingsTab.memory: AgentMemorySettings(
        api,
        onOpenModels: openModels,
      ),
      AgentSettingsTab.connections: AgentConnectionSettings(api),
      AgentSettingsTab.budget: AgentBudgetSettings(api, widget.conversationId),
      AgentSettingsTab.executionSecurity: AgentExecutionSecuritySettings(
        api,
        widget.conversationId,
      ),
    };
    for (final section in sections.values) {
      section.addListener(_changed);
    }
    section?.load();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final section in sections.values) {
      section
        ..removeListener(_changed)
        ..dispose();
    }
    super.dispose();
  }

  void _select(AgentSettingsTab next) {
    if (loading || next == tab) return;
    setState(() => tab = next);
    section?.load();
  }

  List<Widget> _content(BuildContext context) {
    final section = this.section;
    if (section == null) {
      return [
        CaptureGrantSettings(
          api: widget.api,
          initialConversationId: widget.conversationId,
          chooseConversation: false,
        ),
      ];
    }
    final layout = !widget.inline
        ? AgentSettingsLayout.dialog
        : widget.tabs.length == 1
        ? AgentSettingsLayout.inlineSingle
        : AgentSettingsLayout.inlineTabs;
    return [
      if (section.error case final message?)
        DaBanner(
          message: message,
          tone: DaStatusTone.danger,
          margin: const EdgeInsets.only(bottom: 12),
          trailing: daButton(
            variant: ShadButtonVariant.ghost,
            size: ShadButtonSize.sm,
            onPressed: loading ? null : section.load,
            child: const Text('重试'),
          ),
          rounded: true,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        ),
      if (loading) const AgentLoadingPlaceholder(lines: 2),
      ...section.content(context, layout),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return AgentSoftTheme(child: Builder(builder: _buildBody));
  }

  Widget _buildTabBar(BuildContext context, {bool compact = false}) =>
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DaSegmentedControl<AgentSettingsTab>(
          value: tab,
          enabled: !loading,
          compact: compact,
          options: <DaSegmentedOption<AgentSettingsTab>>[
            for (final entry in widget.tabs)
              DaSegmentedOption<AgentSettingsTab>(
                value: entry,
                label: entry.label,
              ),
          ],
          onChanged: (next) {
            if (!loading) _select(next);
          },
        ),
      );

  Widget _buildBody(BuildContext context) {
    final da = context.da;
    if (widget.inline) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (widget.tabs.length > 1) ...<Widget>[
            Align(
              alignment: Alignment.centerLeft,
              child: _buildTabBar(context),
            ),
            const SizedBox(height: 14),
          ],
          DaViewTransition(
            destination: tab,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _content(context),
            ),
          ),
        ],
      );
    }

    final viewport = MediaQuery.sizeOf(context);
    final compact = isCompactViewport(context);
    return Dialog(
      backgroundColor: da.canvas,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: da.borderRadiusHeroPanel,
        side: BorderSide(color: da.rimFlat, width: 0.5),
      ),
      insetPadding: compact
          ? const EdgeInsets.all(12)
          : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: math.min(viewport.width - (compact ? 24 : 48), 840.0),
        height: math.min(viewport.height * 0.86, 660.0),
        child: ColoredBox(
          color: Colors.transparent,
          child: Column(
            children: <Widget>[
              Container(
                height: 48,
                padding: const EdgeInsets.fromLTRB(18, 0, 10, 0),
                child: Row(
                  children: <Widget>[
                    Icon(
                      LucideIcons.slidersHorizontal,
                      size: 16,
                      color: da.accentFg,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Agent 设置',
                        style: da.uiTextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: da.fg,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(LucideIcons.x, size: 16, color: da.fgMuted),
                    ),
                  ],
                ),
              ),
              Divider(height: 0.5, thickness: 0.5, color: da.hairline),
              Expanded(
                child: compact
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Container(
                            color: da.glassClear,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: _buildTabBar(context, compact: true),
                            ),
                          ),
                          Divider(
                            height: 0.5,
                            thickness: 0.5,
                            color: da.hairline,
                          ),
                          Expanded(
                            child: DaViewTransition(
                              destination: tab,
                              child: ListView(
                                padding: const EdgeInsets.all(16),
                                children: _content(context),
                              ),
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: <Widget>[
                          Container(
                            width: 176,
                            color: da.glassClear,
                            child: ListView(
                              padding: const EdgeInsets.all(10),
                              children: <Widget>[
                                DaSlidingTrack(
                                  key: const ValueKey(
                                    'agent-settings-nav-track',
                                  ),
                                  axis: Axis.vertical,
                                  spacing: 3,
                                  selectedIndex: widget.tabs.indexOf(tab),
                                  thumb: DecoratedBox(
                                    key: const ValueKey(
                                      'agent-settings-nav-pill',
                                    ),
                                    decoration: BoxDecoration(
                                      color: da.well,
                                      borderRadius: da.borderRadiusRibbon,
                                    ),
                                  ),
                                  children: <Widget>[
                                    for (final entry in widget.tabs)
                                      _AgentSettingsNavItem(
                                        entry: entry,
                                        selected: tab == entry,
                                        enabled: !loading,
                                        onTap: () => _select(entry),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          VerticalDivider(
                            width: 0.5,
                            thickness: 0.5,
                            color: da.hairline,
                          ),
                          Expanded(
                            child: DaViewTransition(
                              destination: tab,
                              child: ListView(
                                padding: const EdgeInsets.all(22),
                                children: _content(context),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AgentSettingsNavItem extends StatefulWidget {
  const _AgentSettingsNavItem({
    required this.entry,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final AgentSettingsTab entry;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_AgentSettingsNavItem> createState() => _AgentSettingsNavItemState();
}

class _AgentSettingsNavItemState extends State<_AgentSettingsNavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final icon = switch (widget.entry) {
      AgentSettingsTab.skills => LucideIcons.sparkles,
      AgentSettingsTab.approval => LucideIcons.shieldCheck,
      AgentSettingsTab.models => LucideIcons.cpu,
      AgentSettingsTab.memory => LucideIcons.brain,
      AgentSettingsTab.connections => LucideIcons.plug,
      AgentSettingsTab.budget => LucideIcons.gauge,
      AgentSettingsTab.executionSecurity => LucideIcons.shieldCheck,
      AgentSettingsTab.capture => LucideIcons.inbox,
    };
    final iconColor = widget.selected ? da.accentFg : da.fgMuted;
    final fg = widget.selected ? da.fg : da.fgMuted;
    final overlayDuration = DaMotion.fadeOverlayOf(context);
    return Semantics(
      button: true,
      selected: widget.selected,
      enabled: widget.enabled,
      child: DaPressFeedback(
        focusRadius: context.da.borderRadiusControl,
        variant: DaPressVariant.row,
        enabled: widget.enabled,
        onTap: widget.enabled ? widget.onTap : null,
        onHoverChanged: (v) => setState(() => _hovered = v),
        child: DaAnimatedSurface(
          duration: overlayDuration,
          curve: DaMotion.snappyCurve,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: !widget.selected && _hovered && widget.enabled
                ? da.hover
                : Colors.transparent,
            borderRadius: da.borderRadiusControl,
          ),
          child: Row(
            children: <Widget>[
              TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: iconColor),
                duration: overlayDuration,
                curve: DaMotion.snappyCurve,
                builder: (context, color, _) =>
                    Icon(icon, size: 14, color: color ?? iconColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: fg),
                  duration: overlayDuration,
                  curve: DaMotion.snappyCurve,
                  builder: (context, color, _) => Text(
                    widget.entry.label,
                    overflow: TextOverflow.ellipsis,
                    style: da.uiTextStyle(
                      fontSize: 13,
                      fontWeight: widget.selected
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: color ?? fg,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
