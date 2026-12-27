import 'package:desktop_drop/desktop_drop.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../ui/core/ui_core.dart';
import 'html_runtime_preview.dart';

/// Responsive body for `HtmlEditorDialog`: file selector, metadata inputs,
/// drag-and-drop source editor, and sandboxed HTML preview.
class HtmlEditorBody extends StatelessWidget {
  const HtmlEditorBody({
    super.key,
    required this.compact,
    required this.filename,
    required this.loading,
    required this.locked,
    required this.dragging,
    required this.externalResources,
    required this.error,
    required this.canRetryOriginal,
    required this.sourceController,
    required this.titleController,
    required this.captionController,
    required this.heightController,
    required this.heightFocus,
    required this.heightError,
    required this.onHeightChanged,
    required this.previewSource,
    required this.previewExternal,
    required this.previewRevision,
    required this.excludedOrigin,
    required this.onPickFile,
    required this.onRetryLoadOriginal,
    required this.onTitleChanged,
    required this.onExternalResourcesChanged,
    required this.onDragEntered,
    required this.onDragExited,
    required this.onDragDone,
    required this.onSourceChanged,
  });

  final bool compact;
  final String filename;
  final bool loading;
  final bool locked;
  final bool dragging;
  final bool externalResources;
  final String? error;
  final bool canRetryOriginal;
  final TextEditingController sourceController;
  final TextEditingController titleController;
  final TextEditingController captionController;
  final TextEditingController heightController;
  final FocusNode heightFocus;
  final String? heightError;
  final ValueChanged<String> onHeightChanged;
  final String? previewSource;
  final bool previewExternal;
  final int previewRevision;
  final String excludedOrigin;
  final VoidCallback? onPickFile;
  final VoidCallback? onRetryLoadOriginal;
  final ValueChanged<String> onTitleChanged;
  final ValueChanged<bool>? onExternalResourcesChanged;
  final ValueChanged<DropEventDetails> onDragEntered;
  final ValueChanged<DropEventDetails> onDragExited;
  final ValueChanged<DropDoneDetails> onDragDone;
  final ValueChanged<String> onSourceChanged;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final fileControls = Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        daButton(
          variant: ShadButtonVariant.outline,
          size: ShadButtonSize.sm,
          onPressed: onPickFile,
          leading: const Icon(LucideIcons.upload, size: 14),
          child: const Text('选择 HTML 文件'),
        ),
        Tooltip(
          message: filename,
          excludeFromSemantics: true,
          child: DaFileName(
            filename,
            style: da.uiTextStyle(fontSize: 12.5, color: da.fgMuted),
          ),
        ),
        if (loading)
          DaLoadingStatus(
            '正在读取…',
            style: da.uiTextStyle(fontSize: 12.5, color: da.fgMuted),
          ),
        if (canRetryOriginal)
          daButton(
            variant: ShadButtonVariant.ghost,
            size: ShadButtonSize.sm,
            onPressed: onRetryLoadOriginal,
            child: const Text('重试读取'),
          ),
      ],
    );
    Widget metadataField(
      String label,
      TextEditingController controller,
      int limit, {
      ValueChanged<String>? onChanged,
    }) => DaLabeledField(
      label: label,
      trailing: ValueListenableBuilder(
        valueListenable: controller,
        builder: (context, value, _) => Text(
          '${value.text.characters.length}/$limit',
          style: da.uiTextStyle(fontSize: 11, color: da.ink2),
        ),
      ),
      child: TextField(
        style: Theme.of(context).textTheme.bodyMedium,
        controller: controller,
        readOnly: locked,
        onChanged: onChanged,
        maxLength: limit,
        decoration: const InputDecoration(counterText: ''),
      ),
    );
    final titleField = metadataField(
      '标题',
      titleController,
      200,
      onChanged: onTitleChanged,
    );
    final captionField = metadataField('说明（可选）', captionController, 2000);
    final heightField = DaLabeledField(
      label: '高度（280–960）',
      child: TextField(
        style: Theme.of(context).textTheme.bodyMedium,
        controller: heightController,
        focusNode: heightFocus,
        onChanged: onHeightChanged,
        decoration: InputDecoration(errorText: heightError, errorMaxLines: 2),
        readOnly: locked,
        keyboardType: TextInputType.number,
      ),
    );
    final metadataFields = compact
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              titleField,
              const SizedBox(height: 6),
              captionField,
              const SizedBox(height: 6),
              heightField,
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Expanded(child: titleField),
              Expanded(child: captionField),
              SizedBox(width: 176, child: heightField),
            ],
          );
    final externalResourcesSwitch = MergeSemantics(
      child: SettingsRow(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        title: '加载外部资源',
        description: '预览仅允许经检查的公共 HTTPS 静态资源，排除知识库 API。关闭后仅使用内嵌资源。',
        descriptionMaxLines: null,
        onTap: onExternalResourcesChanged == null
            ? null
            : () => onExternalResourcesChanged!(!externalResources),
        trailing: ShadSwitch(
          enabled: onExternalResourcesChanged != null,
          value: externalResources,
          onChanged: onExternalResourcesChanged,
        ),
      ),
    );
    final editor = DropTarget(
      enable: !locked && !loading,
      onDragEntered: onDragEntered,
      onDragExited: onDragExited,
      onDragDone: onDragDone,
      child: DaLabeledField(
        label: 'HTML 源码',
        expand: !compact,
        child: TextField(
          controller: sourceController,
          readOnly: locked || loading,
          expands: !compact,
          maxLines: compact ? 8 : null,
          minLines: compact ? 6 : null,
          textAlignVertical: TextAlignVertical.top,
          onChanged: onSourceChanged,
          style: da.monoTextStyle(fontSize: 12.5),
          decoration: da.textAreaDecoration.copyWith(
            hintText: '粘贴源码或拖入 .html / .htm 文件',
            fillColor: dragging
                ? da.accentSoft
                : da.well.withValues(alpha: 0.55),
            contentPadding: const EdgeInsets.all(12),
          ),
        ),
      ),
    );
    final preview = DaLabeledField(
      label: '预览',
      expand: true,
      child: Container(
        padding: const EdgeInsets.all(1),
        decoration: BoxDecoration(
          color: da.readingSurfaceSolid,
          border: Border.all(color: da.lineStrong),
          borderRadius: da.borderRadiusTile,
        ),
        clipBehavior: Clip.antiAlias,
        child: previewSource == null
            ? Center(
                child: Text(
                  '选择“更新预览”以隔离运行',
                  style: da.uiTextStyle(fontSize: 12.5, color: da.ink2),
                ),
              )
            : HtmlRuntimePreview(
                key: ValueKey(previewRevision),
                cornerRadius: da.radiusTile - 2,
                html: previewSource!,
                externalResources: previewExternal,
                excludedOrigins: [excludedOrigin],
              ),
      ),
    );

    if (compact) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            fileControls,
            const SizedBox(height: 10),
            metadataFields,
            externalResourcesSwitch,
            if (error != null) ...[
              Text(
                error!,
                style: da.uiTextStyle(fontSize: 12.5, color: da.danger),
              ),
              const SizedBox(height: 8),
            ],
            editor,
            const SizedBox(height: 10),
            SizedBox(height: 220, child: preview),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        fileControls,
        const SizedBox(height: 8),
        metadataFields,
        externalResourcesSwitch,
        if (error != null)
          Text(error!, style: da.uiTextStyle(fontSize: 12.5, color: da.danger)),
        const SizedBox(height: 8),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 600) {
                return Column(
                  children: [
                    Expanded(child: editor),
                    const SizedBox(height: 8),
                    Expanded(child: preview),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: editor),
                  const SizedBox(width: 12),
                  Expanded(child: preview),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

List<Widget> buildHtmlEditorActions({
  required bool saving,
  required bool locked,
  required bool loading,
  required bool hasPendingSubmission,
  required VoidCallback onCancel,
  required VoidCallback onPreview,
  required VoidCallback onSubmit,
}) => [
  daButton(
    variant: ShadButtonVariant.ghost,
    size: ShadButtonSize.sm,
    onPressed: saving ? null : onCancel,
    child: Text(hasPendingSubmission ? '放弃并关闭' : '取消'),
  ),
  daButton(
    variant: ShadButtonVariant.outline,
    size: ShadButtonSize.sm,
    onPressed: locked || loading ? null : onPreview,
    child: const Text('更新预览'),
  ),
  daButton(
    size: ShadButtonSize.sm,
    onPressed: saving || loading ? null : onSubmit,
    child: DaBusyLabel(
      busy: saving,
      label: hasPendingSubmission ? '重试提交' : '保存',
      busyLabel: '正在保存',
    ),
  ),
];
