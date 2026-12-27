// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_status_tag.dart';
import 'agent_ask_answers.dart';
import 'agent_timeline_read.dart';

class AgentUserInputHeader extends StatelessWidget {
  const AgentUserInputHeader({
    super.key,
    required this.isApplied,
    required this.hasResponse,
    required this.interactive,
    required this.multiQuestion,
    required this.stepMode,
    required this.showAll,
    required this.activeStep,
    required this.questionCount,
    required this.status,
    required this.statusLabel,
    required this.statusTone,
    required this.titleText,
    required this.summaryText,
    required this.showSubtitle,
    required this.onToggleShowAll,
  });

  final bool isApplied;
  final bool hasResponse;
  final bool interactive;
  final bool multiQuestion;
  final bool stepMode;
  final bool showAll;
  final int activeStep;
  final int questionCount;
  final Object? status;
  final String statusLabel;
  final DaStatusTone statusTone;
  final String titleText;
  final String summaryText;
  final bool showSubtitle;
  final VoidCallback onToggleShowAll;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        isApplied && hasResponse ? 8 : 10,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (isApplied)
                Icon(LucideIcons.circleCheck, size: 13.5, color: da.success)
              else
                Icon(
                  LucideIcons.messageCircleQuestionMark,
                  size: 16,
                  color: da.fgMuted,
                ),
              const SizedBox(width: 7),
              Text(
                isApplied ? '已确认' : '需要你的确认',
                style: da.uiTextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: isApplied ? da.success : da.ink2,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      if (interactive && multiQuestion) ...<Widget>[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: da.subtle,
                            borderRadius: da.borderRadiusMenuItem,
                          ),
                          child: Text(
                            stepMode
                                ? '第 ${activeStep + 1} / $questionCount 题'
                                : '共 $questionCount 题',
                            style: da.uiTextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              height: 1.2,
                              color: da.fgMuted,
                            ),
                          ),
                        ),
                        InkWell(
                          key: const ValueKey('agent-ask-toggle-all'),
                          borderRadius: da.borderRadiusMenuItem,
                          onTap: () {
                            if (!showAll) {
                              const AgentTimelineRead().dispatch(context);
                            }
                            onToggleShowAll();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            child: Text(
                              showAll ? '逐题作答' : '展开全部',
                              style: da.uiTextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: da.accentFg,
                              ),
                            ),
                          ),
                        ),
                      ],
                      AgentStatusTag(
                        label: statusLabel,
                        tone: status == 'pending'
                            ? DaStatusTone.primary
                            : statusTone,
                        showDot: false,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            titleText,
            style: da.uiTextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              height: 1.35,
              color: da.fg,
            ),
          ),
          if (showSubtitle) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              summaryText,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: da.uiTextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: da.fgMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class AgentUserInputStepDots extends StatelessWidget {
  const AgentUserInputStepDots({
    super.key,
    required this.questions,
    required this.activeStep,
    required this.answers,
    required this.onSelectStep,
  });

  final List<Map<String, dynamic>> questions;
  final int activeStep;
  final AgentAskAnswers answers;
  final ValueChanged<int> onSelectStep;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Wrap(
      children: [
        for (var i = 0; i < questions.length; i++)
          Semantics(
            label:
                '第 ${i + 1} 题，${answers.isAnswered(questions[i]) ? '已填写' : '未填写'}',
            button: true,
            selected: activeStep == i,
            child: InkWell(
              key: ValueKey('agent-ask-step-dot-$i'),
              borderRadius: da.borderRadiusRibbon,
              onTap: () => onSelectStep(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
                child: DaAnimatedSurface(
                  duration: DaMotion.resolve(context, DaMotion.snappyDuration),
                  curve: DaMotion.snappyCurve,
                  height: 6,
                  width: i == activeStep ? 16 : 6,
                  decoration: BoxDecoration(
                    color: i == activeStep
                        ? da.accentFg
                        : answers.isAnswered(questions[i])
                        ? da.accentFg.withValues(alpha: .4)
                        : da.hairline,
                    borderRadius: da.borderRadiusFull,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class AgentUserInputFooter extends StatelessWidget {
  const AgentUserInputFooter({
    super.key,
    required this.questionCount,
    required this.canEdit,
    required this.stepMode,
    required this.activeStep,
    required this.onSkip,
    required this.onCancelTask,
    required this.onPreviousStep,
    required this.onNextStep,
    required this.onSubmit,
  });

  final int questionCount;
  final bool canEdit;
  final bool stepMode;
  final int activeStep;
  final VoidCallback onSkip;
  final VoidCallback onCancelTask;
  final VoidCallback onPreviousStep;
  final VoidCallback onNextStep;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final hasNext = stepMode && activeStep < questionCount - 1;
    final hasPrev = stepMode && activeStep > 0;

    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: da.hairline, width: 0.5)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final leftActions = <Widget>[
            daButton(
              variant: ShadButtonVariant.ghost,
              size: ShadButtonSize.sm,
              onPressed: canEdit ? onSkip : null,
              child: Text(
                '跳过，由助手决定',
                style: da.uiTextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: da.fgMuted,
                ),
              ),
            ),
            daButton(
              variant: ShadButtonVariant.ghost,
              size: ShadButtonSize.sm,
              onPressed: canEdit ? onCancelTask : null,
              child: Text(
                '取消任务',
                style: da.uiTextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: da.fgMuted,
                ),
              ),
            ),
          ];
          final rightActions = <Widget>[
            if (hasPrev)
              daButton(
                variant: ShadButtonVariant.outline,
                size: ShadButtonSize.sm,
                onPressed: canEdit ? onPreviousStep : null,
                child: const Text('上一题'),
              ),
            if (hasNext)
              daButton(
                size: ShadButtonSize.sm,
                onPressed: canEdit ? onNextStep : null,
                child: const Text('下一题 →'),
              )
            else
              daButton(
                size: ShadButtonSize.sm,
                onPressed: canEdit ? onSubmit : null,
                child: const Text('提交回复并继续'),
              ),
          ];

          if (constraints.maxWidth < 470 ||
              MediaQuery.textScalerOf(context).scale(14) > 15) {
            return Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[...rightActions, ...leftActions],
            );
          }

          return Row(
            children: <Widget>[
              Wrap(
                spacing: 4,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: leftActions,
              ),
              const Spacer(),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: rightActions,
              ),
            ],
          );
        },
      ),
    );
  }
}
