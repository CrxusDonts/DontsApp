import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'window_chrome.dart';

/// PlatformMenuBar replaces the Edit menu from MainMenu.xib. Send commands
/// to WebKit when it owns first responder, otherwise use Flutter's standard
/// editing actions so read-only fields and local paste handlers stay in charge.
enum MacEditCommand {
  undo(
    '撤销',
    LogicalKeyboardKey.keyZ,
    UndoTextIntent(SelectionChangedCause.keyboard),
  ),
  redo(
    '重做',
    LogicalKeyboardKey.keyZ,
    RedoTextIntent(SelectionChangedCause.keyboard),
  ),
  cut(
    '剪切',
    LogicalKeyboardKey.keyX,
    CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
  ),
  copy('拷贝', LogicalKeyboardKey.keyC, CopySelectionTextIntent.copy),
  paste(
    '粘贴',
    LogicalKeyboardKey.keyV,
    PasteTextIntent(SelectionChangedCause.keyboard),
  ),
  selectAll(
    '全选',
    LogicalKeyboardKey.keyA,
    SelectAllTextIntent(SelectionChangedCause.keyboard),
  );

  const MacEditCommand(this.label, this.key, this.intent);

  final String label;
  final LogicalKeyboardKey key;
  final Intent intent;

  Future<void> invoke({
    MethodChannel channel = WindowChromeController.defaultChannel,
  }) async {
    final focus = FocusManager.instance.primaryFocus;
    try {
      if (await channel.invokeMethod<bool>('performEdit', name) == true) return;
    } on MissingPluginException {
      // Widget tests and Flutter-only hosts have no native editing surface.
    } on PlatformException {
      // The first responder may have changed. Never edit a background field.
      return;
    }
    final context = focus?.context;
    if (context == null || !context.mounted || focus?.hasPrimaryFocus != true) {
      return;
    }
    Actions.maybeInvoke(context, intent);
  }

  PlatformMenuItem get item => PlatformMenuItem(
    label: label,
    shortcut: SingleActivator(key, meta: true, shift: this == redo),
    onSelected: () => unawaited(invoke()),
  );
}

PlatformMenu macEditMenu({VoidCallback? onFind}) => PlatformMenu(
  label: '编辑',
  menus: [
    PlatformMenuItemGroup(
      members: [MacEditCommand.undo.item, MacEditCommand.redo.item],
    ),
    PlatformMenuItemGroup(
      members: [
        MacEditCommand.cut.item,
        MacEditCommand.copy.item,
        MacEditCommand.paste.item,
        MacEditCommand.selectAll.item,
      ],
    ),
    if (onFind != null)
      PlatformMenuItem(
        label: '查找与替换…',
        shortcut: const SingleActivator(LogicalKeyboardKey.keyF, meta: true),
        onSelected: onFind,
      ),
  ],
);

Iterable<PlatformMenuItem> macSystemItems(
  List<PlatformProvidedMenuItemType> types, {
  bool grouped = false,
}) {
  final items = types
      .where(PlatformProvidedMenuItem.hasMenu)
      .map((type) => PlatformProvidedMenuItem(type: type))
      .toList();
  if (!grouped || items.isEmpty) return items;
  return [PlatformMenuItemGroup(members: items)];
}
