import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';

import '../data/asset_service.dart';

/// Scope macOS access to one file. A rejected item must not discard its siblings.
Future<Uint8List> readLocalAttachment(XFile file) async {
  if (file is DropItemDirectory) throw const FormatException('暂不支持文件夹');
  final bookmark = file is DropItem ? file.extraAppleBookmark : null;
  var accessed = false;
  try {
    if (bookmark != null && bookmark.isNotEmpty) {
      accessed = await DesktopDrop.instance
          .startAccessingSecurityScopedResource(bookmark: bookmark);
      if (!accessed) throw const FormatException('无法获得文件访问权限');
    }
    void check(int size) {
      if (!AssetService.isValidUploadSize(size)) {
        throw const FormatException('文件为空或超过 6 MiB');
      }
    }

    check(await file.length());
    final bytes = await file.readAsBytes();
    check(bytes.length);
    return bytes;
  } finally {
    if (accessed && bookmark != null) {
      await DesktopDrop.instance.stopAccessingSecurityScopedResource(
        bookmark: bookmark,
      );
    }
  }
}

String attachmentReadError(XFile file, Object error) =>
    '「${file.name}」${error is FormatException ? error.message : '无法读取文件'}';
