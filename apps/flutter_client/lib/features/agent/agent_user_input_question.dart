// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';
import 'agent_ask_answers.dart';
import 'agent_protocol.dart';

class AgentUserInputQuestion extends StatelessWidget {
  const AgentUserInputQuestion({
    super.key,
    required this.question,
    required this.answers,
    required this.enabled,
    required this.index,
    required this.totalCount,
    required this.showShortcuts,
    required this.customController,
    required this.customFocusNode,
    required this.onToggleOption,
    required this.onCustomChanged,
  });

  final Map<String, dynamic> question;
  final AgentAskAnswers answers;
  final bool enabled;
  final int index;
  final int totalCount;
  final bool showShortcuts;
  final TextEditingController customController;
  final FocusNode customFocusNode;
  final ValueChanged<String> onToggleOption;
  final ValueChanged<String> onCustomChanged;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final id = question['id'] as String;
    final multiple = question['selectionMode'] == 'multiple';
    final requiredQuestion = question['required'] == true;
    final options = agentList(question['options']);
    final prompt = '${question['prompt']}';
    final description = question['description'] is String
        ? (question['description'] as String).trim()
        : '';
    final rawPlaceholder = (question['customInputPlaceholder'] as String?)
        ?.trim();
    final placeholder = rawPlaceholder != null && rawPlaceholder.isNotEmpty
        ? rawPlaceholder
        : '其他要求或补充说明…';
    final metaParts = <String>[
      if (multiple) '可多选',
      if (!requiredQuestion) '选填',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: <Widget>[
            Expanded(
              child: Text.rich(
                TextSpan(
                  style: da.uiTextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    height: 1.45,
                    color: da.fg,
                  ),
                  children: <InlineSpan>[
                    if (totalCount > 1) TextSpan(text: '${index + 1}. '),
                    TextSpan(text: prompt),
                    if (requiredQuestion)
                      TextSpan(
                        text: ' *',
                        style: da.uiTextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: da.primary,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (metaParts.isNotEmpty) ...<Widget>[
              const SizedBox(width: 8),
              Text(
                metaParts.join(' · '),
                style: da.uiTextStyle(fontSize: 11.5, color: da.fgFaint),
              ),
            ],
          ],
        ),
        if (description.isNotEmpty) ...<Widget>[
          const SizedBox(height: 3),
          Text(
            description,
            style: da.uiTextStyle(
              fontSize: 12,
              height: 1.45,
              color: da.fgMuted,
            ),
          ),
        ],
        if (options.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final (optionIndex, option) in options.indexed) ...<Widget>[
                if (optionIndex > 0) const SizedBox(height: 6),
                AgentUserInputOptionTile(
                  option: option,
                  checked: answers.isSelected(id, option['id']),
                  enabled: enabled,
                  multiple: multiple,
                  shortcutLabel:
                      !isCompactViewport(context) &&
                          showShortcuts &&
                          optionIndex < 9
                      ? '${optionIndex + 1}'
                      : null,
                  onTap: () => onToggleOption(option['id'] as String),
                ),
              ],
              if (question['allowCustomInput'] == true) ...<Widget>[
                const SizedBox(height: 6),
                AgentUserInputCustomRow(
                  questionId: id,
                  placeholder: placeholder,
                  enabled: enabled,
                  hasOptions: true,
                  controller: customController,
                  focusNode: customFocusNode,
                  onChanged: onCustomChanged,
                ),
              ],
            ],
          ),
        ] else if (question['allowCustomInput'] == true)
          AgentUserInputCustomRow(
            questionId: id,
            placeholder: placeholder,
            enabled: enabled,
            hasOptions: false,
            controller: customController,
            focusNode: customFocusNode,
            onChanged: onCustomChanged,
          ),
      ],
    );
  }
}

class AgentUserInputCustomRow extends StatelessWidget {
  const AgentUserInputCustomRow({
    super.key,
    required this.questionId,
    required this.placeholder,
    required this.enabled,
    required this.hasOptions,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
  });

  final String questionId;
  final String placeholder;
  final bool enabled;
  final bool hasOptions;
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final active = focusNode.hasFocus || controller.text.trim().isNotEmpty;

    final field = DaAnimatedSize(
      duration: DaMotion.snappyDuration,
      curve: DaMotion.snappyCurve,
      alignment: Alignment.topCenter,
      child: Row(
        crossAxisAlignment: active || !hasOptions
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: <Widget>[
          Padding(
            padding: EdgeInsets.only(top: active || !hasOptions ? 6 : 0),
            child: Icon(
              active || !hasOptions ? LucideIcons.pencil : LucideIcons.plus,
              size: 13.5,
              color: focusNode.hasFocus ? da.primary : da.fgMuted,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: TextField(
              key: ValueKey(questionId),
              controller: controller,
              focusNode: focusNode,
              enabled: enabled,
              maxLength: 1000,
              minLines: hasOptions ? 1 : 2,
              maxLines: active || !hasOptions ? 3 : 1,
              style: da.uiTextStyle(fontSize: 13, height: 1.45, color: da.fg),
              decoration: InputDecoration(
                hintText: placeholder,
                hintStyle: da.uiTextStyle(
                  fontSize: 12.5,
                  color: active || !hasOptions ? da.fgFaint : da.fgMuted,
                ),
                counterText: '',
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 6),
              ),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );

    if (!hasOptions) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: DaAnimatedSurface(
          duration: DaMotion.fadeFastOf(context),
          curve: DaMotion.tactileCurve,
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: da.surface,
            borderRadius: da.borderRadiusTile,
            border: Border.all(
              color: focusNode.hasFocus ? da.accentFg : da.hairline,
              width: focusNode.hasFocus ? 1.2 : 0.5,
            ),
            boxShadow: focusNode.hasFocus ? da.shadowGlass : null,
          ),
          child: field,
        ),
      );
    }

    return DaAnimatedSurface(
      duration: DaMotion.fadeFastOf(context),
      curve: DaMotion.tactileCurve,
      constraints: const BoxConstraints(minHeight: 40),
      decoration: BoxDecoration(
        color: da.surface,
        border: Border.all(color: active ? da.accentFg : da.hairline),
        borderRadius: da.borderRadiusRibbon,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: field,
    );
  }
}

class AgentUserInputOptionTile extends StatefulWidget {
  const AgentUserInputOptionTile({
    super.key,
    required this.option,
    required this.checked,
    required this.enabled,
    required this.multiple,
    this.shortcutLabel,
    required this.onTap,
  });

  final Map<String, dynamic> option;
  final bool checked;
  final bool enabled;
  final bool multiple;
  final String? shortcutLabel;
  final VoidCallback onTap;

  @override
  State<AgentUserInputOptionTile> createState() =>
      _AgentUserInputOptionTileState();
}

class _AgentUserInputOptionTileState extends State<AgentUserInputOptionTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final description = widget.option['description'] as String?;
    final recommended = widget.option['recommended'] == true;
    final checked = widget.checked;
    final bgColor = _hovered && widget.enabled ? da.well : da.surface;
    return Semantics(
      checked: checked,
      inMutuallyExclusiveGroup: !widget.multiple,
      enabled: widget.enabled,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: da.borderRadiusRibbon,
          onHover: (value) => setState(() => _hovered = value),
          onTap: widget.enabled ? widget.onTap : null,
          child: DaAnimatedSurface(
            duration: DaMotion.fadeFastOf(context),
            curve: DaMotion.tactileCurve,
            constraints: BoxConstraints(
              minHeight: isCompactViewport(context) ? 44 : 40,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: da.borderRadiusRibbon,
              border: Border.all(color: checked ? da.accentFg : da.hairline),
            ),
            child: Row(
              children: <Widget>[
                DaAnimatedSurface(
                  duration: DaMotion.fadeFastOf(context),
                  curve: DaMotion.tactileCurve,
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(
                      widget.multiple ? 6 : 9,
                    ),
                    color: checked ? da.action : Colors.transparent,
                    border: Border.all(
                      color: checked ? da.accentFg : da.control,
                      width: 1.5,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: AnimatedScale(
                    scale: checked ? 1 : 0,
                    duration: DaMotion.resolve(
                      context,
                      DaMotion.snappyDuration,
                    ),
                    curve: DaMotion.snappyCurve,
                    child: Icon(
                      LucideIcons.check,
                      size: 12,
                      color: da.onAction,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Text(
                            '${widget.option['label']}',
                            style: da.uiTextStyle(
                              fontSize: 13.5,
                              fontWeight: widget.checked
                                  ? FontWeight.w500
                                  : FontWeight.w400,
                              height: 1.35,
                              color: da.fg,
                            ),
                          ),
                          if (recommended)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: da.accentSoft,
                                borderRadius: da.borderRadiusRibbon,
                              ),
                              child: Text(
                                '推荐',
                                style: da.uiTextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w500,
                                  height: 1.2,
                                  color: da.accentFg,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (description != null &&
                          description.trim().isNotEmpty) ...<Widget>[
                        const SizedBox(height: 2.5),
                        Text(
                          description,
                          style: da.uiTextStyle(
                            fontSize: 12,
                            height: 1.45,
                            color: da.fgMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (widget.shortcutLabel case final shortcut?
                    when widget.enabled) ...<Widget>[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5.5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: widget.checked
                          ? da.surface.withValues(alpha: 0.85)
                          : da.subtle,
                      borderRadius: da.borderRadiusRibbon,
                    ),
                    child: Text(
                      shortcut,
                      style: da.monoTextStyle(
                        fontSize: 10.5,
                        height: 1.15,
                        color: da.fgFaint,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
