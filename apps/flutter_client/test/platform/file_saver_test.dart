import 'package:dontsapp_client/platform/file_saver.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'saveUserFile forwards Android save requests to native file channel',
    () async {
      const channel = MethodChannel('dontsapp/test_android_files');
      MethodCall? captured;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            captured = call;
            return true;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final payload = Uint8List.fromList([80, 75, 3, 4]);
      final saved = await saveUserFile(
        suggestedName: 'dontsapp-export.zip',
        mimeType: 'application/zip',
        bytes: payload,
        useAndroidSaver: true,
        androidChannel: channel,
      );

      expect(saved, isTrue);
      expect(captured?.method, 'saveFile');
      final args = captured?.arguments as Map<Object?, Object?>;
      expect(args['name'], 'dontsapp-export.zip');
      expect(args['mimeType'], 'application/zip');
      expect(args['bytes'], payload);
    },
  );

  test(
    'saveUserFileFromAsync forwards async bytes to Android channel and skips when null',
    () async {
      const channel = MethodChannel('dontsapp/test_android_files_async');
      MethodCall? captured;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            captured = call;
            return true;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final skipped = await saveUserFileFromAsync(
        suggestedName: 'cancelled.txt',
        loadBytes: () async => null,
        useAndroidSaver: true,
        androidChannel: channel,
      );
      expect(skipped, isFalse);
      expect(captured, isNull);

      final payload = Uint8List.fromList([1, 2, 3]);
      final saved = await saveUserFileFromAsync(
        suggestedName: 'note.txt',
        mimeType: 'text/plain',
        loadBytes: () async => payload,
        useAndroidSaver: true,
        androidChannel: channel,
      );
      expect(saved, isTrue);
      expect(captured?.method, 'saveFile');
      final args = captured?.arguments as Map<Object?, Object?>;
      expect(args['name'], 'note.txt');
      expect(args['mimeType'], 'text/plain');
      expect(args['bytes'], payload);
    },
  );
}
