// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../ui/core/ui_core.dart';
import 'agent_approval_settings.dart';
import 'agent_budget_settings.dart';
import 'agent_settings_section.dart';

/// Combined Agent settings section merging default approval strategy and
/// execution limits under the unified "执行与安全" tab.
class AgentExecutionSecuritySettings extends AgentSettingsSection {
  AgentExecutionSecuritySettings(super.api, String? conversationId)
    : approval = AgentApprovalSettings(api),
      budget = AgentBudgetSettings(api, conversationId) {
    approval.addListener(_forward);
    budget.addListener(_forward);
  }

  final AgentApprovalSettings approval;
  final AgentBudgetSettings budget;

  void _forward() {
    if (active) notifyListeners();
  }

  @override
  Future<void> read() async {
    Object? firstError;
    await Future.wait([
      approval.read().catchError((Object e) {
        firstError ??= e;
      }),
      budget.read().catchError((Object e) {
        firstError ??= e;
      }),
    ]);
    if (firstError != null) throw firstError!;
  }

  @override
  void dispose() {
    approval
      ..removeListener(_forward)
      ..dispose();
    budget
      ..removeListener(_forward)
      ..dispose();
    super.dispose();
  }

  @override
  List<Widget> content(BuildContext context, AgentSettingsLayout layout) {
    final da = context.da;
    Widget sectionTitle(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: da.uiTextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: da.ink,
        ),
      ),
    );
    return <Widget>[
      if (layout != AgentSettingsLayout.dialog) sectionTitle('默认审批策略'),
      ...approval.content(context, layout),
      const SizedBox(height: 18),
      if (layout != AgentSettingsLayout.dialog) sectionTitle('执行限制'),
      ...budget.content(context, layout),
    ];
  }
}
