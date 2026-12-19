import 'package:dontsapp_client/ui/core/ui_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('DaSpringCurve hits exact endpoints and stays monotonic in [0, 1]', () {
    const springs = <SpringDescription>[
      DaMotion.springTactile,
      DaMotion.springSnappy,
      DaMotion.springFluid,
      DaMotion.springBouncy,
    ];
    for (final spring in springs) {
      final curve = DaSpringCurve(spring);
      expect(curve.transform(0.0), 0.0);
      expect(curve.transform(1.0), 1.0);
      expect(curve.estimatedDuration, lessThanOrEqualTo(kDaSpringMaxDuration));

      var prev = 0.0;
      for (var i = 1; i <= 40; i++) {
        final v = curve.transform(i / 40);
        expect(v, greaterThanOrEqualTo(prev));
        expect(v, inInclusiveRange(0.0, 1.0));
        prev = v;
      }
    }
  });

  testWidgets(
    'DaSpringController converges under pumpAndSettle, enforces 1000ms cap, and skips ticks when reduced',
    (tester) async {
      late DaSpringController controller;
      await tester.pumpWidget(
        _TickerHost(
          onInit: (vsync) {
            controller = DaSpringController(vsync: vsync, value: 0.0);
          },
          onDispose: () => controller.dispose(),
        ),
      );

      controller.animateToSpring(1.0, spring: DaMotion.springSnappy);
      expect(controller.isAnimating, isTrue);
      await tester.pumpAndSettle();
      expect(controller.isAnimating, isFalse);
      expect(controller.value, 1.0);

      // Even an extreme underdamped spring converges within the 1000ms cap.
      const weaklyDamped = SpringDescription(
        mass: 1.0,
        stiffness: 120.0,
        damping: 0.4,
      );
      controller.animateToSpring(0.0, spring: weaklyDamped);
      expect(controller.isAnimating, isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1001));
      expect(controller.isAnimating, isFalse);
      expect(controller.value, 0.0);

      // Reduced motion jumps immediately with zero scheduled ticks.
      controller.animateToSpring(
        1.0,
        spring: DaMotion.springFluid,
        reduced: true,
      );
      expect(controller.isAnimating, isFalse);
      expect(controller.value, 1.0);
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  testWidgets(
    'DaPressFeedback applies capsule/row spring scale+opacity and skips animation when reduced',
    (tester) async {
      Widget buildHost({required DaPressVariant variant, bool reduced = false}) {
        return MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: DaPressFeedback(
                variant: variant,
                onTap: () {},
                child: const SizedBox(width: 80, height: 36, child: Text('Tap')),
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildHost(variant: DaPressVariant.capsule));
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Tap')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      final scale = tester.widget<AnimatedScale>(find.byType(AnimatedScale));
      final opacity = tester.widget<AnimatedOpacity>(
        find.byType(AnimatedOpacity),
      );
      expect(scale.scale, 0.97);
      expect(opacity.opacity, 0.72);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        1.0,
      );

      await tester.pumpWidget(
        buildHost(variant: DaPressVariant.row, reduced: true),
      );
      expect(find.byType(AnimatedScale), findsNothing);
      expect(find.byType(AnimatedOpacity), findsNothing);
    },
  );
}

class _TickerHost extends StatefulWidget {
  const _TickerHost({required this.onInit, required this.onDispose});

  final void Function(TickerProvider vsync) onInit;
  final VoidCallback onDispose;

  @override
  State<_TickerHost> createState() => _TickerHostState();
}

class _TickerHostState extends State<_TickerHost>
    with SingleTickerProviderStateMixin {
  @override
  void initState() {
    super.initState();
    widget.onInit(this);
  }

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
