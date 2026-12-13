// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../ui/core/ui_core.dart';

class WorkspaceActivityArrow extends StatelessWidget {
  const WorkspaceActivityArrow({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return IconButton(
      tooltip: label,
      icon: Icon(icon, color: onPressed == null ? da.ink3 : da.ink2),
      iconSize: 15,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 30, height: 30),
      padding: EdgeInsets.zero,
      onPressed: onPressed,
    );
  }
}

class WorkspaceActivityLoading extends StatelessWidget {
  const WorkspaceActivityLoading(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: DaLoadingStatus(
        '$label…',
        style: context.da.uiTextStyle(fontSize: 12.5, color: context.da.ink2),
      ),
    ),
  );
}

class WorkspaceActivityRetry extends StatelessWidget {
  const WorkspaceActivityRetry({
    super.key,
    required this.label,
    required this.onRetry,
  });

  final String label;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        Text(label, style: da.uiTextStyle(fontSize: 13, color: da.ink2)),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: da.ink,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            minimumSize: const Size(44, 30),
            shape: const StadiumBorder(),
          ),
          onPressed: onRetry,
          child: Text(
            '重试',
            style: da.uiTextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: da.ink,
            ),
          ),
        ),
      ],
    );
  }
}
