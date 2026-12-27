import 'package:flutter/widgets.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

/// Use when availability is expressed by a nullable callback. ShadButton
/// defaults to enabled even without a handler. Keep its native focus, hover,
/// semantics and styling bound to the same state as activation.
ShadButton daButton({
  Key? key,
  ShadButtonVariant variant = ShadButtonVariant.primary,
  ShadButtonSize? size,
  required VoidCallback? onPressed,
  Widget? leading,
  Widget? trailing,
  EdgeInsetsGeometry? padding,
  double? width,
  double? height,
  FocusNode? focusNode,
  required Widget child,
}) => ShadButton.raw(
  key: key,
  variant: variant,
  size: size,
  enabled: onPressed != null,
  onPressed: onPressed,
  leading: leading,
  trailing: trailing,
  padding: padding,
  width: width,
  height: height,
  focusNode: focusNode,
  child: child,
);
