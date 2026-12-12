import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';

class AgentCopyButton extends StatefulWidget {
  const AgentCopyButton({super.key, required this.label, required this.text});

  final String label;
  final String text;

  @override
  State<AgentCopyButton> createState() => _AgentCopyButtonState();
}

class _AgentCopyButtonState extends State<AgentCopyButton> {
  Timer? _feedback;
  bool _copied = false;

  @override
  void dispose() {
    _feedback?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(AgentCopyButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text) {
      _feedback?.cancel();
      _copied = false;
    }
  }

  Future<void> _copy() async {
    final text = widget.text;
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (!mounted || text != widget.text) return;
      _feedback?.cancel();
      setState(() => _copied = true);
      _feedback = Timer(const Duration(seconds: 2), () {
        setState(() => _copied = false);
      });
    } on PlatformException {
      if (mounted) {
        showKbToast(
          context,
          '无法复制${widget.label}。',
          tone: KbStatusTone.warning,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final kb = context.kb;
    return Semantics(
      liveRegion: _copied,
      child: SizedBox.square(
        dimension: 32,
        child: IconButton(
          tooltip: _copied ? '已复制${widget.label}' : '复制${widget.label}',
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(hoverColor: kb.well),
          onPressed: _copy,
          icon: AnimatedSwitcher(
            duration: KbMotion.viewOf(context),
            child: Icon(
              _copied ? LucideIcons.check : LucideIcons.copy,
              key: ValueKey(_copied),
              color: _copied ? kb.success : kb.ink2,
              size: 15,
            ),
          ),
        ),
      ),
    );
  }
}
