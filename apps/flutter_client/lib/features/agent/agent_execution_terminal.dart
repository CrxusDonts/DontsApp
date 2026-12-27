// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_status_tag.dart';
import 'agent_answer_copy.dart';
import 'agent_timeline_read.dart';

/// Render only the command and output fields returned for this step.
/// No local shell or additional command is involved.
class AgentExecutionTerminal extends StatelessWidget {
  const AgentExecutionTerminal({
    super.key,
    required this.command,
    required this.stdout,
    required this.stderr,
    required this.exitCode,
    required this.directory,
    required this.truncated,
  });

  final String command, stdout;
  final String? stderr, directory;
  final num? exitCode;
  final bool truncated;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final copiedText = [
      if (command.isNotEmpty) command,
      if (stdout.isNotEmpty) stdout,
      if (stderr?.isNotEmpty == true) stderr!,
    ].join('\n');
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: da.codeBg,
        borderRadius: da.borderRadiusTile,
        border: Border.all(color: da.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: Row(
              spacing: 8,
              children: [
                Icon(LucideIcons.terminal, size: 16, color: da.ink2),
                Expanded(
                  child: Text(
                    directory ?? '终端',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: da.uiTextStyle(fontSize: 12.5, color: da.ink2),
                  ),
                ),
                if (exitCode case final code?)
                  AgentStatusTag(
                    label: '退出码 $code',
                    tone: code == 0
                        ? DaStatusTone.success
                        : DaStatusTone.danger,
                  ),
                if (copiedText.isNotEmpty)
                  AgentCopyButton(label: '终端记录', text: copiedText),
              ],
            ),
          ),
          Divider(height: 1, color: da.hairline),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.all(14),
              child: SelectionArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4,
                  children: [
                    if (command.isNotEmpty)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 8,
                        children: [
                          SizedBox(
                            width: 16,
                            child: Text(
                              r'$',
                              style: da.monoTextStyle(
                                fontSize: 12,
                                height: 1.8,
                                color: da.accentFg,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              command,
                              style: da.monoTextStyle(
                                fontSize: 12,
                                height: 1.8,
                                color: da.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    if (stdout.isNotEmpty) _TerminalOutput(output: stdout),
                    if (stderr case final error? when error.isNotEmpty)
                      _TerminalOutput(
                        key: const ValueKey('stderr'),
                        output: error,
                        error: true,
                      ),
                    if (truncated)
                      Text(
                        '服务端已截断记录',
                        style: da.uiTextStyle(fontSize: 12, color: da.warning),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TerminalOutput extends StatefulWidget {
  const _TerminalOutput({super.key, required this.output, this.error = false});
  final String output;
  final bool error;

  @override
  State<_TerminalOutput> createState() => _TerminalOutputState();
}

class _TerminalOutputState extends State<_TerminalOutput> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final lines = widget.output.trimRight().split('\n');
    final foldable = lines.length > 5;
    return Padding(
      padding: const EdgeInsets.only(left: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (foldable)
            ShadButton.ghost(
              size: ShadButtonSize.sm,
              onPressed: () {
                const AgentTimelineRead().dispatch(context);
                setState(() => _expanded = !_expanded);
              },
              child: Text(_expanded ? '收起输出' : '展开前 ${lines.length - 4} 行'),
            ),
          Semantics(
            label: widget.error ? '错误输出' : '标准输出',
            child: Text(
              foldable && !_expanded
                  ? lines.skip(lines.length - 4).join('\n')
                  : widget.output,
              style: da.monoTextStyle(
                fontSize: 12,
                height: 1.8,
                color: widget.error ? da.danger : da.ink2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
