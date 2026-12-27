// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../data/api_client.dart';
import '../../ui/core/ui_core.dart';
import 'settings_ui_helpers.dart';

class DevicesSettingsSection extends StatefulWidget {
  const DevicesSettingsSection({super.key, required this.api});

  final ApiClient api;

  @override
  State<DevicesSettingsSection> createState() => _DevicesSettingsSectionState();
}

class _DevicesSettingsSectionState extends State<DevicesSettingsSection> {
  static const _pageSize = 20;
  List<Map<String, dynamic>> devices = [];
  int page = 1, total = 0;
  int _requestedDevicesPage = 1;
  bool loadingDevices = false;
  bool changingDevices = false;
  String? deviceError;

  @override
  void initState() {
    super.initState();
    _loadDevices();
  }

  Future<void> _loadDevices([int? targetPage]) async {
    if (loadingDevices) return;
    final requestedPage = targetPage ?? _requestedDevicesPage;
    setState(() {
      loadingDevices = true;
      deviceError = null;
      _requestedDevicesPage = requestedPage;
    });
    try {
      final raw = await widget.api.get(
        '/api/v1/auth/devices',
        query: {'page': requestedPage, 'pageSize': _pageSize},
      );
      final data = Map<String, dynamic>.from(raw as Map);
      final items = (data['items'] as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      if (!mounted) return;
      setState(() {
        devices = items;
        page = requestedPage;
        total = data['total'] as int;
      });
    } catch (failure) {
      if (mounted) setState(() => deviceError = '加载设备失败。请重试。');
    } finally {
      if (mounted) setState(() => loadingDevices = false);
    }
  }

  Future<void> revoke(Map device) async {
    final accepted = await showDaDialog<bool>(
      context: context,
      builder: (dialogContext) => ensureDaShadTheme(
        dialogContext,
        child: DaDialog.alert(
          title: const Text('撤销设备授权？'),
          description: Text('撤销后，${device['clientName']} 需要重新登录。'),
          actions: <Widget>[
            ShadButton.outline(
              size: ShadButtonSize.sm,
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            ShadButton.destructive(
              size: ShadButtonSize.sm,
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('撤销授权'),
            ),
          ],
        ),
      ),
    );
    if (accepted != true || !mounted || changingDevices || loadingDevices) {
      return;
    }
    setState(() {
      changingDevices = true;
      deviceError = null;
    });
    try {
      await widget.api.post(
        '/api/v1/auth/devices/${Uri.encodeComponent(device['id'] as String)}/revoke',
      );
      if (mounted) await _loadDevices();
    } catch (e) {
      if (mounted) setState(() => deviceError = '撤销失败。请重新读取设备后重试。');
    } finally {
      if (mounted) setState(() => changingDevices = false);
    }
  }

  String _formatDeviceMeta(Map<String, dynamic> item) {
    final created = formatChineseDateTime(item['createdAt']);
    final expires = formatChineseDateTime(item['expiresAt']);
    final revoked = formatChineseDateTime(item['revokedAt']);
    final parts = <String>[
      if (created.isNotEmpty) '创建 $created',
      if (expires.isNotEmpty) '到期 $expires',
      if (revoked.isNotEmpty) '已撤销 $revoked',
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SettingsSectionHeader(
          title: '设备与会话',
          description: '查看并管理当前账号的桌面客户端、CLI 与浏览器扩展会话。',
        ),
        if (deviceError case final message?)
          DaBanner.notice(
            message: message,
            tone: DaStatusTone.danger,
            trailing: ShadButton.outline(
              size: ShadButtonSize.sm,
              onPressed: () => _loadDevices(_requestedDevicesPage),
              child: const Text('重试'),
            ),
          ),
        if (loadingDevices && devices.isEmpty)
          DaSkeleton(
            enabled: true,
            child: SettingsGroup(
              title: '已授权设备',
              children: <Widget>[
                for (var i = 0; i < 3; i++)
                  const SettingsRow(
                    title: 'DontsApp macOS 客户端',
                    description: '创建 2026年11月24日 09:00 · 到期 2026年12月24日 09:00',
                    trailing: SizedBox(width: 54, height: 26),
                  ),
              ],
            ),
          )
        else if (devices.isEmpty && deviceError == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: DaGlassPanel(
              radius: da.radiusPanel,
              child: const DaEmptyState(
                icon: LucideIcons.monitorSmartphone,
                title: '暂无设备',
                description: '当前账号下没有已记录的设备会话。',
              ),
            ),
          )
        else if (devices.isNotEmpty)
          SettingsGroup(
            title: '已授权设备',
            children: <Widget>[
              for (final item in devices)
                SettingsRow(
                  leading: Icon(
                    LucideIcons.laptop,
                    size: 16,
                    color: item['revokedAt'] != null ? da.fgFaint : da.fgMuted,
                  ),
                  title: '${item['clientName']}',
                  description: _formatDeviceMeta(item),
                  trailing: item['revokedAt'] != null
                      ? const DaStatusPill(
                          label: '已撤销',
                          tone: DaStatusTone.neutral,
                        )
                      : ShadButton.outline(
                          size: ShadButtonSize.sm,
                          enabled: !changingDevices && !loadingDevices,
                          foregroundColor: da.danger,
                          hoverForegroundColor: da.danger,
                          onPressed: changingDevices || loadingDevices
                              ? null
                              : () => revoke(item),
                          child: const Text('撤销'),
                        ),
                ),
            ],
          ),
        if (page > 1 || total > _pageSize)
          Row(
            children: <Widget>[
              if (loadingDevices)
                DaLoadingStatus(
                  '正在加载第 $_requestedDevicesPage 页设备…',
                  style: da.uiTextStyle(fontSize: 12, color: da.fgMuted),
                )
              else
                Text(
                  '第 $page 页 · 共 $total 台',
                  style: da
                      .uiTextStyle(fontSize: 12, color: da.fgMuted)
                      .copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              const Spacer(),
              ShadButton.outline(
                size: ShadButtonSize.sm,
                enabled: page > 1 && !loadingDevices,
                onPressed: page > 1 && !loadingDevices
                    ? () => _loadDevices(page - 1)
                    : null,
                child: const Text('上一页'),
              ),
              const SizedBox(width: 8),
              ShadButton.outline(
                size: ShadButtonSize.sm,
                enabled: page * _pageSize < total && !loadingDevices,
                onPressed: page * _pageSize < total && !loadingDevices
                    ? () => _loadDevices(page + 1)
                    : null,
                child: const Text('下一页'),
              ),
            ],
          ),
      ],
    );
  }
}
