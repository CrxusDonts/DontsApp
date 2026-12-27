// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'da_tokens.dart';

extension DaTextArea on DaTokens {
  /// Material resolves state borders before the base border. Keep the same
  /// outline throughout focus changes, including on a growing text field.
  InputDecoration get textAreaDecoration {
    final outline = OutlineInputBorder(
      borderRadius: borderRadiusTile,
      borderSide: BorderSide(color: lineStrong),
    );
    final error = outline.copyWith(borderSide: BorderSide(color: danger));
    return InputDecoration(
      alignLabelWithHint: true,
      filled: true,
      fillColor: surface,
      contentPadding: const EdgeInsets.all(14),
      border: outline,
      enabledBorder: outline,
      disabledBorder: outline,
      focusedBorder: outline.copyWith(
        borderSide: BorderSide(color: accent, width: 1.5),
      ),
      errorBorder: error,
      focusedErrorBorder: error.copyWith(
        borderSide: BorderSide(color: danger, width: 1.5),
      ),
    );
  }
}
