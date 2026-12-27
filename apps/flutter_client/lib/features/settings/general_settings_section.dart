import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../data/account_preferences.dart';
import '../../platform/android_updater_bridge.dart';
import '../../ui/core/ui_core.dart';
import 'android_update_card.dart';

class GeneralSettingsSection extends StatelessWidget {
  const GeneralSettingsSection({
    super.key,
    required this.preferences,
    required this.androidUpdateKey,
    this.androidUpdaterBridge,
    this.androidUpdateVersion,
  });

  final AccountPreferences preferences;
  final GlobalKey androidUpdateKey;
  final AndroidUpdaterBridge? androidUpdaterBridge;
  final String? androidUpdateVersion;

  Widget _preferenceRow({
    required String label,
    required String description,
    required String field,
    required Map<String, String> choices,
    required Map<String, dynamic> values,
  }) => SettingsRow(
    title: label,
    description: description,
    trailing: DaSegmentedControl<String>(
      value: values[field] as String,
      fontSize: 12.5,
      itemPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
      options: [
        for (final entry in choices.entries)
          DaSegmentedOption(value: entry.key, label: entry.value),
      ],
      onChanged: (value) => preferences.update(field, value),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ListenableBuilder(
          listenable: preferences,
          builder: (context, _) {
            final da = context.da;
            final values = preferences.values;
            final failed =
                preferences.status == AccountPreferencesStatus.failed;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SettingsSectionHeader(
                  title: '通用',
                  description: '外观偏好会自动保存，并在其他设备上恢复。',
                  trailing: Semantics(
                    liveRegion: true,
                    label: preferences.status == AccountPreferencesStatus.saved
                        ? '账号偏好已保存'
                        : null,
                    child: preferences.status == AccountPreferencesStatus.saving
                        ? DaLoadingStatus(
                            '保存中…',
                            style: da.uiTextStyle(fontSize: 12, color: da.ink2),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
                if (failed || preferences.error != null)
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          DaStatusPill(
                            label: preferences.hasPendingEdits
                                ? '保存失败'
                                : '读取失败',
                            tone: DaStatusTone.danger,
                            showDot: false,
                          ),
                          if (preferences.error case final message?)
                            Text(
                              message,
                              style: da.uiTextStyle(
                                fontSize: 12,
                                color: da.danger,
                              ),
                            ),
                          ShadButton.outline(
                            size: ShadButtonSize.sm,
                            onPressed: preferences.retry,
                            child: const Text('重试'),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (values == null &&
                    preferences.status == AccountPreferencesStatus.reading)
                  DaSkeleton(
                    enabled: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SettingsGroup(
                          title: '界面主题',
                          children: [
                            Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              child: Row(
                                spacing: 8,
                                children: [
                                  for (final label in ['浅色', '深色', '跟随系统'])
                                    Expanded(
                                      child: SizedBox(
                                        height: 108,
                                        child: Center(child: Text(label)),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        SettingsGroup(
                          title: '外观与阅读',
                          children: [
                            SettingsRow(
                              title: '文章字体',
                              description: '正文阅读与编辑默认字体',
                              trailing: SizedBox(width: 112, height: 28),
                            ),
                            SettingsRow(
                              title: '文章宽度',
                              description: '文档阅读区行宽',
                              trailing: SizedBox(width: 96, height: 28),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                else if (values != null) ...[
                  SettingsGroup(
                    title: '界面主题',
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                        child: _ThemeThumbnailPicker(
                          value: values['theme'] as String,
                          onChanged: (value) =>
                              preferences.update('theme', value),
                        ),
                      ),
                    ],
                  ),
                  SettingsGroup(
                    title: '外观与阅读',
                    children: [
                      _preferenceRow(
                        label: '文章字体',
                        description: '控制正文编辑与阅读的字体风格',
                        field: 'documentFont',
                        choices: const {'sans': '无衬线', 'serif': '衬线'},
                        values: values,
                      ),
                      _preferenceRow(
                        label: '文章宽度',
                        description: '标准行宽为 680 像素，宽栏适合代码和表格',
                        field: 'documentWidth',
                        choices: const {'standard': '标准', 'wide': '宽'},
                        values: values,
                      ),
                      _ReadingSpecimen(
                        serif: values['documentFont'] == 'serif',
                        wide: values['documentWidth'] == 'wide',
                      ),
                    ],
                  ),
                ],
                if (Platform.isAndroid ||
                    androidUpdaterBridge != null) ...<Widget>[
                  const SizedBox(height: 16),
                  KeyedSubtree(
                    key: androidUpdateKey,
                    child: AndroidUpdateCard(
                      key: ValueKey(androidUpdateVersion),
                      bridge: androidUpdaterBridge,
                    ),
                  ),
                ] else if (Platform.isMacOS) ...<Widget>[
                  const SizedBox(height: 16),
                  SettingsGroup(
                    title: '应用更新',
                    children: <Widget>[
                      SettingsRow(
                        title: 'macOS 更新',
                        description: '正式版会自动检查更新，发现新版本后由你确认安装。',
                        trailing: ShadButton.outline(
                          size: ShadButtonSize.sm,
                          onPressed: () =>
                              const MethodChannel('dontsapp/lifecycle')
                                  .invokeMethod<void>('checkForUpdates'),
                          child: const Text('检查更新'),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ThemeThumbnailPicker extends StatelessWidget {
  const _ThemeThumbnailPicker({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return RadioGroup<String>(
      groupValue: value,
      onChanged: (next) {
        if (next != null && next != value) onChanged(next);
      },
      child: Row(
        children: [
          for (final (id, label) in const [
            ('light', '浅色'),
            ('dark', '深色'),
            ('system', '跟随系统'),
          ]) ...[
            if (id != 'light') const SizedBox(width: 10),
            Expanded(
              child: DaRadioChoice<String>(
                value: id,
                radius: context.da.borderRadiusTile,
                builder: (context, hovered) => _ThemeThumbnailCard(
                  mode: id,
                  label: label,
                  selected: value == id,
                  hovered: hovered,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ThemeThumbnailCard extends StatelessWidget {
  const _ThemeThumbnailCard({
    required this.mode,
    required this.label,
    required this.selected,
    required this.hovered,
  });

  final String mode;
  final String label;
  final bool selected;
  final bool hovered;

  Widget _miniScene(DaTokens palette) {
    Widget stroke(Color color, double fraction, double height) =>
        FractionallySizedBox(
          widthFactor: fraction,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: color,
              borderRadius: palette.borderRadiusTrack,
            ),
          ),
        );
    return ColoredBox(
      color: palette.canvas,
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (mode != 'system') ...[
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette.well,
                    borderRadius: palette.borderRadiusTrack,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Column(
                      children: [
                        stroke(palette.accent.withValues(alpha: .65), 1, 3),
                        const SizedBox(height: 4),
                        stroke(palette.ink.withValues(alpha: .15), 1, 3),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
            ],
            Expanded(
              flex: 3,
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: palette.borderRadiusTrack,
                  border: Border.all(color: palette.hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    stroke(palette.ink.withValues(alpha: .85), .6, 5),
                    const SizedBox(height: 4),
                    stroke(palette.ink.withValues(alpha: .2), 1, 3),
                    const Spacer(),
                    stroke(palette.action, .4, 5),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final preview = switch (mode) {
      'light' => _miniScene(DaTokens.light),
      'dark' => _miniScene(DaTokens.dark),
      _ => Row(
        children: <Widget>[
          Expanded(child: _miniScene(DaTokens.light)),
          Expanded(child: _miniScene(DaTokens.dark)),
        ],
      ),
    };

    final icon = switch (mode) {
      'light' => LucideIcons.sun,
      'dark' => LucideIcons.moon,
      _ => LucideIcons.monitor,
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final scaled = MediaQuery.textScalerOf(context).scale(13);
        final roomy = width >= 128;
        final withMarker = width >= scaled * 4 + 40;
        final withIcon = width >= scaled * 4 + 64;
        return DaAnimatedSurface(
          duration: DaMotion.fadeFastOf(context),
          curve: DaMotion.tactileCurve,
          padding: EdgeInsets.all(roomy ? 9 : 5),
          decoration: BoxDecoration(
            color: selected
                ? da.accentSoft
                : hovered
                ? da.hover
                : Colors.transparent,
            borderRadius: da.borderRadiusTile,
            border: Border.all(
              color: selected ? da.accent : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: da.borderRadiusRibbon,
                child: SizedBox(height: roomy ? 74 : 48, child: preview),
              ),
              SizedBox(height: roomy ? 9 : 6),
              Row(
                children: [
                  if (withIcon) ...[
                    Icon(
                      icon,
                      size: 13,
                      color: selected ? da.accentFg : da.ink2,
                    ),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      label,
                      style: da.uiTextStyle(
                        fontSize: roomy ? 13 : 12,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: da.ink,
                      ),
                    ),
                  ),
                  if (withMarker)
                    Container(
                      width: 15,
                      height: 15,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected ? da.action : da.lineStrong,
                        ),
                        color: selected ? da.action : Colors.transparent,
                      ),
                      child: selected
                          ? Icon(
                              LucideIcons.check,
                              size: 10,
                              color: da.onAction,
                            )
                          : null,
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ReadingSpecimen extends StatelessWidget {
  const _ReadingSpecimen({required this.serif, required this.wide});

  final bool serif;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final font = serif ? '衬线' : '无衬线';
    final layout = wide ? '宽栏阅读' : '标准宽度';
    final text = serif ? da.serifTextStyle() : da.uiTextStyle();
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 6,
            spacing: 8,
            children: [
              Text(
                '实时阅读预览',
                style: da.uiTextStyle(fontSize: 12, color: da.ink2),
              ),
              DaStatusPill(label: '$font · $layout'),
            ],
          ),
          const SizedBox(height: 10),
          DaGlassPanel(
            color: da.readingSurface,
            radius: da.radiusTile,
            padding: const EdgeInsets.all(16),
            child: LayoutBuilder(
              builder: (context, limits) => Center(
                child: DaAnimatedSurface(
                  key: const ValueKey('settings-reading-sample'),
                  duration: DaMotion.resolve(context, DaMotion.fluidDuration),
                  curve: DaMotion.fluidCurve,
                  width: wide || limits.maxWidth <= 440 ? limits.maxWidth : 440,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '沿河散步',
                        style: text.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          height: 1.6,
                          color: da.ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '过了桥，沿河再走十分钟，就能看见那家旧书店。推开门，窗边摊着一本地图，上面有人用铅笔画了一条通往山里的小路。',
                        style: text.copyWith(
                          fontSize: 13.5,
                          height: 1.9,
                          color: da.ink2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
