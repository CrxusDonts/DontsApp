import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Locate the editable control by its visible form label or inline hint.
Finder labeledTextField(String label) => find.byElementPredicate((element) {
  final field = element.widget;
  return field is TextField &&
      (element.findAncestorWidgetOfExactType<DaLabeledField>()?.label ==
              label ||
          field.decoration?.labelText == label ||
          field.decoration?.hintText == label);
});
