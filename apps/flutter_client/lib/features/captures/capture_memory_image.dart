// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:dontsapp_client/data/platform_image_decoder.dart';

/// Renders [bytes] with `Image.memory`, falling back to [PlatformImageDecoder]
/// when Flutter's built-in codec rejects formats such as AVIF or HEIC.
class CaptureMemoryImage extends StatefulWidget {
  const CaptureMemoryImage({
    super.key,
    required this.bytes,
    required this.fit,
    required this.errorBuilder,
    this.width,
    this.height,
    this.semanticLabel,
    this.cacheWidth,
    this.frameBuilder,
  });

  final Uint8List bytes;
  final double? width;
  final double? height;
  final BoxFit fit;
  final String? semanticLabel;
  final int? cacheWidth;
  final ImageFrameBuilder? frameBuilder;
  final WidgetBuilder errorBuilder;

  @override
  State<CaptureMemoryImage> createState() => _CaptureMemoryImageState();
}

class _CaptureMemoryImageState extends State<CaptureMemoryImage> {
  Uint8List? _decodedPng;
  bool _decodeAttempted = false;

  @override
  void initState() {
    super.initState();
    _decodedPng = PlatformImageDecoder.peekPng(widget.bytes);
  }

  @override
  void didUpdateWidget(covariant CaptureMemoryImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.bytes, widget.bytes)) {
      _decodedPng = PlatformImageDecoder.peekPng(widget.bytes);
      _decodeAttempted = false;
    }
  }

  void _triggerNativeFallback() {
    if (_decodeAttempted || _decodedPng != null) return;
    _decodeAttempted = true;
    final source = widget.bytes;
    PlatformImageDecoder.decodeToPng(source).then((png) {
      if (!mounted || !identical(source, widget.bytes) || png == null) return;
      setState(() => _decodedPng = png);
    });
  }

  @override
  Widget build(BuildContext context) {
    final activeBytes = _decodedPng ?? widget.bytes;
    return Image.memory(
      activeBytes,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      gaplessPlayback: true,
      semanticLabel: widget.semanticLabel,
      cacheWidth: widget.cacheWidth,
      frameBuilder: widget.frameBuilder,
      errorBuilder: (context, _, _) {
        if (_decodedPng == null && !_decodeAttempted) {
          _triggerNativeFallback();
        }
        return widget.errorBuilder(context);
      },
    );
  }
}
