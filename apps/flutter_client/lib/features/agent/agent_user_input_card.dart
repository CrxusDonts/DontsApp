// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_ask_answers.dart';
import 'agent_ask_decision.dart';
import 'agent_ask_receipt.dart';
import 'agent_controller.dart';
import 'agent_protocol.dart';
import 'agent_ui_kit.dart';
import 'agent_user_input_chrome.dart';
import 'agent_user_input_question.dart';

/// A proposal can contain several questions. Step navigation and the full
/// form use the same choices, custom text and pending decision.
class AgentUserInputCard extends StatefulWidget {
  const AgentUserInputCard({
    super.key,
    required this.controller,
    required this.proposal,
    this.initialDetail,
  });

  final AgentController controller;
  final Map<String, dynamic> proposal;
  final Map<String, dynamic>? initialDetail;

  @override
  State<AgentUserInputCard> createState() => _AgentUserInputCardState();
}

class _AgentUserInputCardState extends State<AgentUserInputCard> {
  final _answers = AgentAskAnswers();
  final _customControllers = <String, TextEditingController>{};
  final _customFocusNodes = <String, FocusNode>{};
  final _cardFocusNode = FocusNode(debugLabel: 'agent-ask-card');
  late final AgentAskDecision _decision;
  String? _validationError;
  bool _showAll = false;
  int _currentStep = 0;

  bool get _isEditingCustomInput =>
      _customFocusNodes.values.any((node) => node.hasFocus);

  @override
  void initState() {
    super.initState();
    _decision = AgentAskDecision(
      widget.controller,
      widget.proposal,
      detail: widget.initialDetail,
      onActionStarted: () => _validationError = null,
    )..addListener(_decisionChanged);
    if (_decision.detail == null) _decision.load();
  }

  @override
  void didUpdateWidget(covariant AgentUserInputCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _decision.update(widget.controller, widget.proposal);
  }

  void _decisionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _decision.dispose();
    for (final controller in _customControllers.values) {
      controller.dispose();
    }
    for (final node in _customFocusNodes.values) {
      node.dispose();
    }
    _cardFocusNode.dispose();
    super.dispose();
  }

  TextEditingController _controllerFor(String questionId) =>
      _customControllers.putIfAbsent(
        questionId,
        () => TextEditingController(text: _answers.customText(questionId)),
      );

  FocusNode _focusNodeFor(String questionId) =>
      _customFocusNodes.putIfAbsent(questionId, () {
        final node = FocusNode(debugLabel: 'ask-custom-$questionId');
        node.addListener(() {
          if (mounted) setState(() {});
        });
        return node;
      });

  void _toggleOption(
    Map<String, dynamic> question,
    String optionId, {
    bool requestCardFocus = true,
  }) {
    setState(() {
      _answers.toggleOption(question, optionId);
      _validationError = null;
    });
    if (requestCardFocus) _cardFocusNode.requestFocus();
  }

  void _submit(List<Map<String, dynamic>> questions) {
    switch (_answers.prepare(questions)) {
      case AgentAskValidationFailure(:final questionIndex, :final message):
        setState(() {
          if (!_showAll && questions.length > 1) _currentStep = questionIndex;
          _validationError = message;
        });
      case AgentAskPreparedAnswers(:final answers):
        _decision.decide('respond', answers: answers);
    }
  }

  KeyEventResult _handleKeyEvent(
    KeyEvent event,
    List<Map<String, dynamic>> questions, {
    required bool interactive,
    required bool canEdit,
  }) {
    if (!interactive || !canEdit || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    if (_isEditingCustomInput ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isAltPressed) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    final stepMode = !_showAll && questions.length > 1;
    final clampedStep = _currentStep.clamp(0, questions.length - 1);

    const digitKeys = <LogicalKeyboardKey>[
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
      LogicalKeyboardKey.digit8,
      LogicalKeyboardKey.digit9,
    ];
    final digitIndex = digitKeys.indexOf(key);
    if (digitIndex >= 0 && (stepMode || questions.length == 1)) {
      final question = questions[clampedStep];
      final options = agentList(question['options']);
      if (digitIndex < options.length) {
        final optionId = options[digitIndex]['id'];
        if (optionId is String) {
          _toggleOption(question, optionId, requestCardFocus: false);
          return KeyEventResult.handled;
        }
      }
    }

    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (stepMode && clampedStep < questions.length - 1) {
        setState(() {
          _currentStep = clampedStep + 1;
          _validationError = null;
        });
      } else {
        _submit(questions);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _buildQuestion(
    Map<String, dynamic> question, {
    required bool enabled,
    required int index,
    required int totalCount,
    required bool showShortcuts,
  }) {
    final id = question['id'] as String;
    return AgentUserInputQuestion(
      question: question,
      answers: _answers,
      enabled: enabled,
      index: index,
      totalCount: totalCount,
      showShortcuts: showShortcuts,
      customController: _controllerFor(id),
      customFocusNode: _focusNodeFor(id),
      onToggleOption: (optionId) => _toggleOption(question, optionId),
      onCustomChanged: (value) => setState(() {
        _answers.setCustomText(id, value);
        _validationError = null;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ensureDaShadTheme(context, child: Builder(builder: _buildBody));
  }

  Widget _buildBody(BuildContext context) {
    final da = context.da;
    final proposal = _decision.proposal;
    final input = agentMap(_decision.detail?['userInput']);
    final questions = agentList(input['questions']);
    final response = agentMap(input['response']);
    final status = proposal['status'];
    final interactive =
        status == 'pending' && response.isEmpty && questions.isNotEmpty;
    final canEdit =
        !_decision.busy &&
        !_decision.loading &&
        !_decision.pending &&
        _decision.loadError == null;
    final multiQuestion = questions.length > 1;
    final stepMode = interactive && multiQuestion && !_showAll;
    final activeStep = questions.isEmpty
        ? 0
        : _currentStep.clamp(0, questions.length - 1);

    final (statusLabel, statusTone) = switch (status) {
      'applied' => ('已回复', DaStatusTone.success),
      'rejected' => ('已取消任务', DaStatusTone.neutral),
      'expired' => ('已过期', DaStatusTone.neutral),
      'cancelled' => ('已取消', DaStatusTone.neutral),
      'conflicted' => ('已冲突', DaStatusTone.danger),
      'unknown' => ('结果未知', DaStatusTone.warning),
      'executing' => ('正在处理', DaStatusTone.primary),
      _ => ('等待回复', DaStatusTone.warning),
    };

    final summaryText = agentQuestionSummary(proposal['summary']);
    final title = (input['title'] as String?)?.trim() ?? '';
    final titleText = title.isNotEmpty
        ? title
        : summaryText.isNotEmpty
        ? summaryText
        : '需要你确认';
    final contextText = input['context'] is String
        ? (input['context'] as String).trim()
        : '';
    final showSubtitle =
        summaryText.isNotEmpty &&
        summaryText != titleText &&
        summaryText != contextText;
    final isApplied = status == 'applied';

    return Focus(
      focusNode: _cardFocusNode,
      onKeyEvent: (_, event) => _handleKeyEvent(
        event,
        questions,
        interactive: interactive,
        canEdit: canEdit,
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            clipBehavior: Clip.antiAlias,
            decoration: da.agentPanel(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                AgentUserInputHeader(
                  isApplied: isApplied,
                  hasResponse: response.isNotEmpty,
                  interactive: interactive,
                  multiQuestion: multiQuestion,
                  stepMode: stepMode,
                  showAll: _showAll,
                  activeStep: activeStep,
                  questionCount: questions.length,
                  status: status,
                  statusLabel: statusLabel,
                  statusTone: statusTone,
                  titleText: titleText,
                  summaryText: summaryText,
                  showSubtitle: showSubtitle,
                  onToggleShowAll: () => setState(() {
                    _showAll = !_showAll;
                    _validationError = null;
                  }),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    2,
                    16,
                    isApplied && response.isNotEmpty ? 14 : 16,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (contextText.isNotEmpty)
                        Text(
                          contextText,
                          style: da.uiTextStyle(
                            fontSize: 12.5,
                            height: 1.55,
                            color: da.fgMuted,
                          ),
                        ),
                      if (_decision.loading)
                        Padding(
                          padding: EdgeInsets.only(
                            top: contextText.isNotEmpty ? 8 : 0,
                          ),
                          child: Semantics(
                            label: '正在读取确认问题',
                            child: const ExcludeSemantics(
                              child: AgentLoadingPlaceholder(
                                lines: 3,
                                padding: EdgeInsets.symmetric(vertical: 4),
                              ),
                            ),
                          ),
                        ),
                      if (_decision.loadError case final error?)
                        DaBanner(
                          message: error,
                          tone: DaStatusTone.danger,
                          margin: EdgeInsets.only(
                            top: contextText.isNotEmpty || _decision.loading
                                ? 8
                                : 0,
                          ),
                          trailing: daButton(
                            variant: ShadButtonVariant.outline,
                            size: ShadButtonSize.sm,
                            onPressed: _decision.busy ? null : _decision.load,
                            child: const Text('重新读取'),
                          ),
                          rounded: true,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                        ),
                      if (response.isNotEmpty)
                        AgentAskReceipt(
                          questions: questions,
                          response: response,
                          topSpacing: contextText.isNotEmpty ? 8 : 0,
                        )
                      else if (interactive) ...<Widget>[
                        if (stepMode) ...<Widget>[
                          if (contextText.isNotEmpty) const SizedBox(height: 8),
                          AgentUserInputStepDots(
                            questions: questions,
                            activeStep: activeStep,
                            answers: _answers,
                            onSelectStep: (step) => setState(() {
                              _currentStep = step;
                              _validationError = null;
                            }),
                          ),
                          const SizedBox(height: 10),
                          _buildQuestion(
                            questions[activeStep],
                            enabled: canEdit,
                            index: activeStep,
                            totalCount: questions.length,
                            showShortcuts: true,
                          ),
                        ] else
                          for (final (index, question)
                              in questions.indexed) ...<Widget>[
                            if (index > 0)
                              const SizedBox(height: 16)
                            else if (contextText.isNotEmpty)
                              const SizedBox(height: 10),
                            _buildQuestion(
                              question,
                              enabled: canEdit,
                              index: index,
                              totalCount: questions.length,
                              showShortcuts: questions.length == 1,
                            ),
                          ],
                        if (_validationError case final error?)
                          Semantics(
                            liveRegion: true,
                            child: DaBanner(
                              message: error,
                              tone: DaStatusTone.danger,
                              margin: const EdgeInsets.only(top: 10),
                              rounded: true,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                            ),
                          ),
                        AgentUserInputFooter(
                          questionCount: questions.length,
                          canEdit: canEdit,
                          stepMode: stepMode,
                          activeStep: activeStep,
                          onSkip: () =>
                              _decision.decide('respond', skipped: true),
                          onCancelTask: () => _decision.decide('reject'),
                          onPreviousStep: () => setState(() {
                            _currentStep = activeStep - 1;
                            _validationError = null;
                          }),
                          onNextStep: () => setState(() {
                            _currentStep = activeStep + 1;
                            _validationError = null;
                          }),
                          onSubmit: () => _submit(questions),
                        ),
                      ],
                      if (_decision.actionError case final error?)
                        Semantics(
                          liveRegion: true,
                          child: DaBanner(
                            message: error,
                            tone: DaStatusTone.danger,
                            margin: const EdgeInsets.only(top: 10),
                            rounded: true,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                          ),
                        ),
                      if (_decision.pending ||
                          status == 'unknown' ||
                          status == 'executing')
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: <Widget>[
                              daButton(
                                variant: ShadButtonVariant.outline,
                                size: ShadButtonSize.sm,
                                onPressed: _decision.busy || _decision.loading
                                    ? null
                                    : _decision.check,
                                child: const Text('核实结果'),
                              ),
                              if (_decision.pending && status == 'pending')
                                daButton(
                                  variant: ShadButtonVariant.outline,
                                  size: ShadButtonSize.sm,
                                  onPressed: _decision.busy || _decision.loading
                                      ? null
                                      : _decision.retry,
                                  child: const Text('重试原操作'),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
