// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'da_tokens.dart';

/// Screen contexts share a quiet, opaque canvas in both appearances.
enum DaAtmosphereVariant { quiet, scenic, warmScenic }

class DaAtmosphereBackdrop extends StatelessWidget {
  const DaAtmosphereBackdrop({
    super.key,
    this.variant = DaAtmosphereVariant.quiet,
    this.child,
  });

  final DaAtmosphereVariant variant;
  final Widget? child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.da.canvas,
    child: child ?? const SizedBox.expand(),
  );
}

/// Convenience [Scaffold] with [DaAtmosphereBackdrop] painted edge-to-edge
/// behind [SafeArea] and status/navigation insets.
class DaAtmosphereScaffold extends StatelessWidget {
  const DaAtmosphereScaffold({
    super.key,
    this.variant = DaAtmosphereVariant.quiet,
    required this.body,
    this.resizeToAvoidBottomInset,
  });

  final DaAtmosphereVariant variant;
  final Widget body;
  final bool? resizeToAvoidBottomInset;

  @override
  Widget build(BuildContext context) {
    return DaAtmosphereBackdrop(
      variant: variant,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: resizeToAvoidBottomInset,
        body: body,
      ),
    );
  }
}
