import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import '../documents/document_block_diff_card.dart';
import '../documents/document_version_comparison.dart';
import 'agent_soft_theme.dart';

enum AgentTextEdit { equal, remove, insert }

typedef AgentDiffRun = ({AgentTextEdit edit, String text});

final _digit = RegExp(r'^\d$');

// Group numbers after segmentation so the digits in keycap emoji stay attached.
List<String> _diffTokens(String text) {
  final chars = text.characters.toList(growable: false);
  bool digit(int i) => i >= 0 && i < chars.length && _digit.hasMatch(chars[i]);
  final tokens = <String>[];
  for (var i = 0; i < chars.length;) {
    final start = i;
    if (const {'+', '−', '-'}.contains(chars[i]) &&
        !digit(i - 1) &&
        digit(i + 1)) {
      i++;
    }
    if (!digit(i)) {
      tokens.add(chars[i++]);
      continue;
    }
    do {
      i++;
    } while (digit(i) ||
        (digit(i + 1) && (chars[i] == '.' || chars[i] == ',')));
    tokens.add(chars.sublist(start, i).join());
  }
  return tokens;
}

/// Compute edits over graphemes so emoji and combining marks stay intact.
/// Large replacements still show the full old/new text, with their common
/// edges factored out, without allocating an unbounded comparison table.
List<AgentDiffRun> agentDiffText(String before, String after) {
  if (before == after) return [(edit: AgentTextEdit.equal, text: before)];
  if (before.length + after.length > 32768) {
    return [
      if (before.isNotEmpty) (edit: AgentTextEdit.remove, text: before),
      if (after.isNotEmpty) (edit: AgentTextEdit.insert, text: after),
    ];
  }
  final a = _diffTokens(before);
  final b = _diffTokens(after);
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    start++;
  }
  var endA = a.length;
  var endB = b.length;
  while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
    endA--;
    endB--;
  }
  final runs = <AgentDiffRun>[];
  void append(AgentTextEdit edit, List<String> chars, int from, int to) {
    if (from < to) runs.add((edit: edit, text: chars.sublist(from, to).join()));
  }

  append(AgentTextEdit.equal, a, 0, start);
  final rows = endA - start + 1;
  final cols = endB - start + 1;
  if (rows == 1 || cols == 1 || rows * cols > 65536) {
    append(AgentTextEdit.remove, a, start, endA);
    append(AgentTextEdit.insert, b, start, endB);
  } else {
    final lcs = Uint16List(rows * cols);
    int at(int i, int j) => (i - start) * cols + j - start;
    for (var i = endA - 1; i >= start; i--) {
      for (var j = endB - 1; j >= start; j--) {
        final k = at(i, j);
        lcs[k] = a[i] == b[j]
            ? lcs[k + cols + 1] + 1
            : lcs[k + cols] >= lcs[k + 1]
            ? lcs[k + cols]
            : lcs[k + 1];
      }
    }

    var i = start;
    var j = start;
    while (i < endA || j < endB) {
      final oldI = i;
      final oldJ = j;
      while (i < endA && j < endB && a[i] == b[j]) {
        i++;
        j++;
      }
      if (i > oldI) {
        append(AgentTextEdit.equal, a, oldI, i);
        continue;
      }
      while (i < endA || j < endB) {
        if (i < endA && j < endB && a[i] == b[j]) break;
        if (j == endB || (i < endA && lcs[at(i + 1, j)] >= lcs[at(i, j + 1)])) {
          i++;
        } else {
          j++;
        }
      }
      append(AgentTextEdit.remove, a, oldI, i);
      append(AgentTextEdit.insert, b, oldJ, j);
    }
  }
  append(AgentTextEdit.equal, a, endA, a.length);
  return runs;
}

/// The immutable proposal is decided as a whole. This control only changes
/// how a reader compares the two versions of the same block.
class AgentProposalInlineDiff extends StatefulWidget {
  const AgentProposalInlineDiff({
    super.key,
    required this.label,
    required this.before,
    required this.after,
    this.position,
  });

  factory AgentProposalInlineDiff.block(VersionBlockChange change) {
    final from = change.beforePosition;
    final to = change.afterPosition;
    return AgentProposalInlineDiff(
      key: ValueKey((from, to)),
      label: change.kind,
      before: versionBlockText(change.before),
      after: versionBlockText(change.after),
      position: change.moved && from != null && to != null
          ? '第 $from 块 → 第 $to 块'
          : to == null && from == null
          ? null
          : '第 ${to ?? from} 块',
    );
  }

  final String label, before, after;
  final String? position;

  @override
  State<AgentProposalInlineDiff> createState() =>
      _AgentProposalInlineDiffState();
}

class _AgentProposalInlineDiffState extends State<AgentProposalInlineDiff> {
  bool _separate = false;
  late List<AgentDiffRun> _runs = agentDiffText(widget.before, widget.after);

  @override
  void didUpdateWidget(AgentProposalInlineDiff oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.before != widget.before || oldWidget.after != widget.after) {
      _separate = false;
      _runs = agentDiffText(widget.before, widget.after);
    }
  }

  @override
  Widget build(BuildContext context) {
    final kb = context.kb;
    final same = widget.before == widget.after;
    final body = kb.uiTextStyle(fontSize: 14, height: 1.8, color: kb.ink);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: kb.agentPanel(),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  [widget.label, ?widget.position].join(' · '),
                  style: kb.uiTextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: kb.ink2,
                  ),
                ),
              ),
              if (!same)
                AgentSoftIconButton(
                  tooltip: _separate ? '查看行内差异' : '查看修改前后',
                  icon: _separate ? LucideIcons.alignLeft : LucideIcons.rows2,
                  onPressed: () => setState(() => _separate = !_separate),
                ),
            ],
          ),
          if (_separate) ...[
            DocumentDiffBlockLine(
              label: '修改前',
              text: widget.before,
              bg: kb.dangerTint,
              accent: kb.danger,
            ),
            DocumentDiffBlockLine(
              label: '修改后',
              text: widget.after,
              bg: kb.successTint,
              accent: kb.success,
            ),
          ] else
            SelectableText.rich(
              TextSpan(
                style: body,
                children: [
                  for (final (index, run) in _runs.indexed) ...[
                    if (run.edit == AgentTextEdit.insert &&
                        index > 0 &&
                        _runs[index - 1].edit == AgentTextEdit.remove)
                      TextSpan(
                        text: ' → ',
                        semanticsLabel: ' ',
                        style: TextStyle(color: kb.ink2),
                      ),
                    TextSpan(
                      text: run.text,
                      semanticsLabel: switch (run.edit) {
                        AgentTextEdit.remove => '移除 ${run.text}',
                        AgentTextEdit.insert => '新增 ${run.text}',
                        AgentTextEdit.equal => null,
                      },
                      style: switch (run.edit) {
                        AgentTextEdit.remove => TextStyle(
                          color: kb.danger,
                          backgroundColor: kb.dangerTint,
                          decoration: TextDecoration.lineThrough,
                          decorationColor: kb.danger,
                        ),
                        AgentTextEdit.insert => TextStyle(
                          color: kb.success,
                          backgroundColor: kb.successTint,
                        ),
                        AgentTextEdit.equal => null,
                      },
                    ),
                  ],
                ],
              ),
            ),
          if (same && widget.label == '修改')
            Text(
              '文本相同，请在预览中核对格式或内容块变化。',
              style: kb.uiTextStyle(fontSize: 12, color: kb.ink2),
            ),
        ],
      ),
    );
  }
}
