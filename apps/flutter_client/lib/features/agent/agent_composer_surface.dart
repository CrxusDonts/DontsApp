// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../ui/core/ui_core.dart';

const agentToolbarInsets = EdgeInsets.fromLTRB(8, 4, 16, 16);

class AgentComposerControls extends StatelessWidget {
  const AgentComposerControls({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    ),
  );
}

/// Shared across conversation locations. Each host owns the actions it offers
/// and the controller into which the user types.
class AgentComposerSurface extends StatelessWidget {
  const AgentComposerSurface({
    super.key,
    required this.focusNode,
    this.activeDrag = false,
    required this.child,
  });

  final FocusNode focusNode;
  final bool activeDrag;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return ListenableBuilder(
      listenable: focusNode,
      builder: (context, child) => DaAnimatedSurface(
        duration: DaMotion.fadeFastOf(context),
        curve: DaMotion.tactileCurve,
        key: const ValueKey('agent-composer-surface'),
        decoration: BoxDecoration(
          color: da.readingSurface,
          borderRadius: da.borderRadiusHeroPanel,
          border: Border.all(
            color: activeDrag || focusNode.hasFocus ? da.amber : da.rimFlat,
            width: .5,
          ),
          boxShadow: da.shadowGlass,
        ),
        child: child,
      ),
      child: ClipRRect(borderRadius: da.borderRadiusHeroPanel, child: child),
    );
  }
}

TextField agentComposerField(
  BuildContext context, {
  Key? key,
  required FocusNode focusNode,
  required TextEditingController controller,
  required bool readOnly,
  required String hint,
  bool hasChips = false,
  ValueChanged<String>? onChanged,
}) {
  final da = context.da;
  return TextField(
    key: key,
    focusNode: focusNode,
    readOnly: readOnly,
    controller: controller,
    onChanged: onChanged,
    minLines: 2,
    maxLines: 6,
    style: da.uiTextStyle(fontSize: 14, height: 1.5, color: da.ink),
    decoration: InputDecoration(
      isDense: true,
      filled: false,
      hintText: hint,
      hintStyle: da.uiTextStyle(fontSize: 14, color: da.ink2),
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      contentPadding: EdgeInsets.fromLTRB(16, hasChips ? 8 : 14, 16, 6),
    ),
  );
}
