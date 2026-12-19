import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const MethodChannel _defaultAndroidFileChannel = MethodChannel(
  'dontsapp/android_files',
);

@visibleForTesting
Future<bool> Function({
  required String suggestedName,
  required Uint8List bytes,
  required String mimeType,
})?
testSaveUserFileOverride;

/// Prompts the user to save [bytes] to a chosen location.
///
/// Uses `ACTION_CREATE_DOCUMENT` on Android (where `file_selector`'s
/// `getSaveLocation` is unsupported) and `file_selector` on desktop platforms.
/// Returns `false` if the user cancels the save dialog.
Future<bool> saveUserFile({
  required String suggestedName,
  required Uint8List bytes,
  String mimeType = 'application/octet-stream',
  List<XTypeGroup> acceptedTypeGroups = const [],
  bool? useAndroidSaver,
  MethodChannel? androidChannel,
}) async {
  if (testSaveUserFileOverride case final override?) {
    return override(
      suggestedName: suggestedName,
      bytes: bytes,
      mimeType: mimeType,
    );
  }
  final isAndroid = useAndroidSaver ?? (!kIsWeb && Platform.isAndroid);
  if (isAndroid) {
    final channel = androidChannel ?? _defaultAndroidFileChannel;
    final saved = await channel.invokeMethod<bool>('saveFile', <String, Object>{
      'name': suggestedName,
      'mimeType': mimeType,
      'bytes': bytes,
    });
    return saved == true;
  }
  final location = await getSaveLocation(
    suggestedName: suggestedName,
    acceptedTypeGroups: acceptedTypeGroups,
  );
  if (location == null) return false;
  await XFile.fromData(
    bytes,
    name: suggestedName,
    mimeType: mimeType,
  ).saveTo(location.path);
  return true;
}

/// Prompts for destination (on desktop before downloading) and saves lazily
/// loaded [loadBytes], using Android's `ACTION_CREATE_DOCUMENT` on Android.
Future<bool> saveUserFileFromAsync({
  required String suggestedName,
  required Future<Uint8List?> Function() loadBytes,
  String mimeType = 'application/octet-stream',
  List<XTypeGroup> acceptedTypeGroups = const [],
  bool? useAndroidSaver,
  MethodChannel? androidChannel,
}) async {
  if (testSaveUserFileOverride case final override?) {
    final bytes = await loadBytes();
    if (bytes == null) return false;
    return override(
      suggestedName: suggestedName,
      bytes: bytes,
      mimeType: mimeType,
    );
  }
  final isAndroid = useAndroidSaver ?? (!kIsWeb && Platform.isAndroid);
  if (isAndroid) {
    final bytes = await loadBytes();
    if (bytes == null) return false;
    return saveUserFile(
      suggestedName: suggestedName,
      bytes: bytes,
      mimeType: mimeType,
      acceptedTypeGroups: acceptedTypeGroups,
      useAndroidSaver: true,
      androidChannel: androidChannel,
    );
  }
  final location = await getSaveLocation(
    suggestedName: suggestedName,
    acceptedTypeGroups: acceptedTypeGroups,
  );
  if (location == null) return false;
  final bytes = await loadBytes();
  if (bytes == null) return false;
  await XFile.fromData(
    bytes,
    name: suggestedName,
    mimeType: mimeType,
  ).saveTo(location.path);
  return true;
}
