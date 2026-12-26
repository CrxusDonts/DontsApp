import 'package:dontsapp_client/features/subscriptions/subscription_dialogs.dart';
import 'package:dontsapp_client/ui/core/da_image_gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('double tap keeps the image anchor and toggles back to fit', (
    tester,
  ) async {
    final controller = TransformationController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: DaImageGestures(
          controller: controller,
          fit: .5,
          child: InteractiveViewer(
            transformationController: controller,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    const point = Offset(180, 100);
    Future<void> twice() async {
      await tester.tapAt(point);
      await tester.pump(const Duration(milliseconds: 90));
      await tester.tapAt(point);
      await tester.pumpAndSettle();
    }

    await twice();
    expect(controller.value.getMaxScaleOnAxis(), 2);
    expect(controller.toScene(point), point);
    await twice();
    expect(controller.value, Matrix4.identity());
  });
  testWidgets(
    'excerpt navigation keeps range until confirmed and handles reversed boundaries',
    (tester) async {
      String? excerpt;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  excerpt = await promptSubscriptionExcerpt(
                    context,
                    '甲\n\n乙\n\n丙',
                  );
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('按段落选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('丙').first);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(find.text('1 / 20,000'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('【起】乙'), findsOneWidget);
      await tester.ensureVisible(find.text('存入摘录'));
      await tester.tap(find.text('存入摘录'));
      await tester.pumpAndSettle();
      expect(excerpt, '乙\n\n丙');
    },
  );
}
