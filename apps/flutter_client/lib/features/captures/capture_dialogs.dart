// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/data/api_client.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

/// Pushes a scrim-backed dialog route and awaits full dismissal animation.
Future<T?> showCaptureModalDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) async {
  final route = DialogRoute<T>(
    context: context,
    builder: builder,
    barrierDismissible: barrierDismissible,
    barrierColor: context.da.scrim,
  );
  final value = await Navigator.of(context).push(route);
  await route.completed;
  return value;
}

/// Confirms abandoning unsaved capture input before switching or leaving.
Future<bool> showCaptureDiscardDialog(BuildContext context) async {
  final da = context.da;
  final discard = await showDaDialog<bool>(
    context: context,
    builder: (dialogContext) => ensureDaShadTheme(
      dialogContext,
      child: AlertDialog(
        backgroundColor: da.readingSurfaceSolid,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: da.borderRadiusHeroPanel,
          side: BorderSide(color: da.rimFlat, width: 0.5),
        ),
        title: Text(
          '收集内容尚未保存',
          style: da.uiTextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: da.ink,
          ),
        ),
        content: Text(
          '离开会放弃当前窗口中的内容。',
          style: da.uiTextStyle(fontSize: 13.5, color: da.ink2),
        ),
        actions: [
          ShadButton.outline(
            size: ShadButtonSize.sm,
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('继续编辑'),
          ),
          ShadButton.destructive(
            size: ShadButtonSize.sm,
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('放弃并离开'),
          ),
        ],
      ),
    ),
  );
  return discard == true;
}

/// Permanent-deletion confirmation modal for trashed capture cards.
Future<bool?> showCaptureDeleteDialog({
  required BuildContext context,
  required String displayTitle,
  required bool Function() sameScope,
  required Future<void> Function() onDelete,
}) {
  var deleting = false;
  String? failure;
  return showCaptureModalDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialog) => StatefulBuilder(
      builder: (context, update) {
        final da = context.da;
        return PopScope(
          canPop: !deleting,
          child: AlertDialog(
            backgroundColor: da.readingSurfaceSolid,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: da.borderRadiusHeroPanel,
              side: BorderSide(color: da.rimFlat, width: 0.5),
            ),
            title: Text(
              '永久删除这张卡片？',
              style: da.uiTextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: da.ink,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayTitle,
                  style: da.uiTextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '永久删除后无法恢复，相关追记与快照内容也会一并清除。',
                  style: da.uiTextStyle(
                    fontSize: 13,
                    height: 1.55,
                    color: da.fgMuted,
                  ),
                ),
                if (failure case final message?) ...[
                  const SizedBox(height: 10),
                  DaBanner(
                    message: message,
                    tone: DaStatusTone.danger,
                    rounded: true,
                    bordered: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                autofocus: true,
                onPressed: deleting ? null : () => Navigator.pop(dialog, false),
                child: const Text('取消'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: da.dangerSolid,
                  foregroundColor: da.onDanger,
                ),
                onPressed: deleting
                    ? null
                    : () async {
                        if (!sameScope()) {
                          update(() => failure = '请重新登录原账号后重试。');
                          return;
                        }
                        update(() {
                          deleting = true;
                          failure = null;
                        });
                        try {
                          await onDelete();
                        } on ApiException catch (error) {
                          if (error.statusCode != 404) {
                            failure =
                                error.statusCode == null ||
                                    error.statusCode! >= 500
                                ? '删除结果未确认，可以重试。'
                                : '永久删除失败，请刷新后核对卡片状态。';
                          }
                        } catch (_) {
                          failure = '删除结果未确认，可以重试。';
                        }
                        if (!dialog.mounted) return;
                        if (failure == null) {
                          Navigator.pop(dialog, true);
                        } else {
                          update(() => deleting = false);
                        }
                      },
                child: DaBusyLabel(
                  busy: deleting,
                  label: '确认永久删除',
                  busyLabel: '正在删除',
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// Modal dialog for editing an existing capture follow-up entry.
Future<void> showCaptureEditEntryDialog({
  required BuildContext context,
  required String initialBody,
  required Future<void> Function(String value, bool Function() dialogMounted)
  onSave,
}) async {
  final controller = TextEditingController(text: initialBody);
  var saving = false;
  String? problem;
  await showCaptureModalDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, update) {
        final da = context.da;
        return AlertDialog(
          backgroundColor: da.readingSurfaceSolid,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: da.borderRadiusHeroPanel,
            side: BorderSide(color: da.rimFlat, width: 0.5),
          ),
          title: Text(
            '编辑追记',
            style: da.uiTextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: da.ink,
            ),
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: controller,
                  maxLines: 5,
                  minLines: 3,
                  decoration: da.textAreaDecoration,
                  readOnly: saving,
                ),
                if (problem != null) ...[
                  const SizedBox(height: 10),
                  DaBanner(
                    message: problem!,
                    tone: DaStatusTone.danger,
                    rounded: true,
                    bordered: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final value = controller.text.trim();
                      if (value.isEmpty) {
                        update(() => problem = '追记不能为空。');
                        return;
                      }
                      update(() {
                        saving = true;
                        problem = null;
                      });
                      try {
                        await onSave(value, () => dialogContext.mounted);
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext);
                        }
                      } catch (e) {
                        if (dialogContext.mounted) {
                          update(() => problem = '保存失败，请重试：$e');
                        }
                      } finally {
                        if (dialogContext.mounted) {
                          update(() => saving = false);
                        }
                      }
                    },
              child: DaBusyLabel(busy: saving, label: '保存', busyLabel: '保存中'),
            ),
          ],
        );
      },
    ),
  );
  controller.dispose();
}
