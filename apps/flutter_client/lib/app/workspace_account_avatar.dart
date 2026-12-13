import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../data/api_client.dart';
import '../data/asset_service.dart';
import '../features/agent/agent_workspace_cache.dart';
import '../ui/core/ui_core.dart';

/// Circular account avatar displaying a protected image asset when available,
/// falling back cleanly to the first character of [displayName] or a user icon.
class WorkspaceAccountAvatar extends StatefulWidget {
  const WorkspaceAccountAvatar({
    super.key,
    this.api,
    this.displayName = '',
    this.avatarAssetId,
    this.size = 24,
    this.fontSize,
    this.backgroundColor,
    this.borderColor,
    this.borderWidth = 0,
  });

  final ApiClient? api;
  final String displayName;
  final String? avatarAssetId;
  final double size;
  final double? fontSize;
  final Color? backgroundColor;
  final Color? borderColor;
  final double borderWidth;

  @override
  State<WorkspaceAccountAvatar> createState() => _WorkspaceAccountAvatarState();
}

class _WorkspaceAccountAvatarState extends State<WorkspaceAccountAvatar> {
  Uint8List? _bytes;
  bool _failed = false;
  int _request = 0;
  CancelToken? _cancelToken;

  @override
  void initState() {
    super.initState();
    _syncImage(notify: false);
  }

  @override
  void didUpdateWidget(WorkspaceAccountAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.api != oldWidget.api ||
        widget.avatarAssetId != oldWidget.avatarAssetId) {
      _syncImage(notify: false);
    }
  }

  @override
  void dispose() {
    _request++;
    _cancelToken?.cancel();
    super.dispose();
  }

  void _syncImage({required bool notify}) {
    final req = ++_request;
    _cancelToken?.cancel();
    _cancelToken = null;
    final api = widget.api;
    final assetId = widget.avatarAssetId?.trim();
    if (api == null || assetId == null || assetId.isEmpty) {
      _bytes = null;
      _failed = false;
      if (notify && mounted) setState(() {});
      return;
    }
    final cache = AgentAssetMemoryCache.forApi(api);
    final cached = cache.get(assetId);
    if (cached != null) {
      _bytes = cached;
      _failed = false;
      if (notify && mounted) setState(() {});
      return;
    }
    _bytes = null;
    _failed = false;
    if (notify && mounted) setState(() {});
    final epoch = cache.epoch;
    final token = CancelToken();
    _cancelToken = token;
    unawaited(
      AssetService(api)
          .readWithLimit(
            assetId,
            AssetService.maxUploadBytes,
            cancelToken: token,
          )
          .then(
            (bytes) {
              cache.put(assetId, bytes, expectedEpoch: epoch);
              if (!mounted ||
                  req != _request ||
                  widget.api != api ||
                  widget.avatarAssetId?.trim() != assetId) {
                return;
              }
              setState(() {
                _bytes = bytes;
                _failed = false;
              });
            },
            onError: (Object _, StackTrace _) {
              if (!mounted ||
                  req != _request ||
                  widget.api != api ||
                  widget.avatarAssetId?.trim() != assetId) {
                return;
              }
              setState(() {
                _failed = true;
              });
            },
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final trimmed = widget.displayName.trim();
    final initial = trimmed.isEmpty
        ? null
        : String.fromCharCode(trimmed.runes.first).toUpperCase();
    final bytes = _bytes;

    final Widget fallback = initial != null
        ? Text(
            initial,
            style: da.uiTextStyle(
              fontSize: widget.fontSize ?? (widget.size * 0.45),
              fontWeight: FontWeight.w600,
              height: 1.0,
              color: da.ink,
            ),
          )
        : Icon(LucideIcons.user, size: widget.size * 0.52, color: da.ink2);

    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: widget.backgroundColor ?? da.well,
        shape: BoxShape.circle,
        border: widget.borderWidth > 0 && widget.borderColor != null
            ? Border.all(color: widget.borderColor!, width: widget.borderWidth)
            : null,
      ),
      alignment: Alignment.center,
      child: bytes != null && !_failed
          ? ClipOval(
              child: Image.memory(
                bytes,
                width: widget.size,
                height: widget.size,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => Center(child: fallback),
              ),
            )
          : fallback,
    );
  }
}
