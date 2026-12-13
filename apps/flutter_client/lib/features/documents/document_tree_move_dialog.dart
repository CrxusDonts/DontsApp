import 'dart:math';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'document_tree_move.dart';
import 'document_ui_helpers.dart';

Future<String?> showDocumentTreeMoveDialog(
  BuildContext context,
  List<dynamic> tree,
  String id,
) async {
  final items = flattenDocumentTree(tree);
  final index = items.indexWhere((item) => item.id == id);
  if (index < 0) return null;
  final parent = items[index].parentId;
  final excluded = excludedTreeParents(tree, id);
  return showDaDialog<String>(
    context: context,
    builder: (context) {
      final da = context.da;
      Widget option({
        required Key key,
        required String label,
        required bool enabled,
        required double indent,
        required IconData icon,
        required String value,
      }) => Material(
        color: Colors.transparent,
        child: Semantics(
          enabled: enabled,
          button: true,
          child: InkWell(
            key: key,
            borderRadius: da.borderRadiusRibbon,
            hoverColor: da.hover,
            splashFactory: NoSplash.splashFactory,
            onTap: enabled ? () => Navigator.pop(context, value) : null,
            child: Padding(
              padding: EdgeInsets.fromLTRB(12 + indent, 9, 12, 9),
              child: Row(
                children: [
                  Icon(icon, size: 15, color: enabled ? da.ink2 : da.ink3),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: da.uiTextStyle(
                        fontSize: 13.5,
                        color: enabled ? da.ink : da.ink3,
                      ),
                    ),
                  ),
                  if (!enabled)
                    Text(
                      '当前位置',
                      style: da.uiTextStyle(fontSize: 11.5, color: da.ink3),
                    ),
                ],
              ),
            ),
          ),
        ),
      );

      return DocumentDialogFrame(
        key: const ValueKey('move-document-dialog'),
        title: '移动「${items[index].title}」',
        subtitle: '选择新的上级位置',
        width: 440,
        height: 400,
        body: ListView(
          padding: const EdgeInsets.all(10),
          children: [
            option(
              key: const ValueKey('move-target-root'),
              label: '工作区顶层',
              enabled: parent != null,
              indent: 0,
              icon: LucideIcons.folderRoot,
              value: '',
            ),
            for (final item in items)
              if (!excluded.contains(item.id))
                option(
                  key: ValueKey('move-target-${item.id}'),
                  label: item.title,
                  enabled: parent != item.id,
                  indent: min(item.depth, 8) * 14.0,
                  icon: item.hasChildren
                      ? LucideIcons.folder
                      : LucideIcons.fileText,
                  value: item.id,
                ),
          ],
        ),
        actions: [
          ShadButton.outline(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
        ],
      );
    },
  );
}
