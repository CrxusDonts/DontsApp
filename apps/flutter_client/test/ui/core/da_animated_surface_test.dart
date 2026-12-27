// Shares Flutter Material primitives with UI tests.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

int _c255(double v) => (v * 255.0).round();

Widget _wrap(Brightness brightness, Widget child) {
  final theme = workspaceTheme(brightness);
  return buildWorkspaceShadApp(
    themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
    appBuilder: (_) => MaterialApp(
      theme: theme,
      darkTheme: theme,
      themeMode: brightness == Brightness.dark
          ? ThemeMode.dark
          : ThemeMode.light,
      home: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  group('daLerpColorPremultiplied', () {
    test('returns exact endpoints and handles null safely', () {
      final well = DaTokens.light.well;
      expect(daLerpColorPremultiplied(null, null, 0.5), isNull);
      expect(daLerpColorPremultiplied(well, Colors.transparent, 0.0), well);
      expect(
        daLerpColorPremultiplied(well, Colors.transparent, 1.0),
        Colors.transparent,
      );
      expect(daLerpColorPremultiplied(null, well, 0.0), isNull);
      expect(daLerpColorPremultiplied(null, well, 1.0), well);
      expect(daLerpColorPremultiplied(well, null, 0.0), well);
      expect(daLerpColorPremultiplied(well, null, 1.0), isNull);
    });

    test(
      'light well <-> transparent scales alpha without dark midpoint flash',
      () {
        final well = DaTokens.light.well;
        const backdrop = Color(0xFFF7F7F6);
        for (final t in <double>[0.1, 0.25, 0.5, 0.75, 0.9]) {
          final mid = daLerpColorPremultiplied(well, Colors.transparent, t)!;
          expect(_c255(mid.r), _c255(well.r));
          expect(_c255(mid.g), _c255(well.g));
          expect(_c255(mid.b), _c255(well.b));
          expect(mid.a, closeTo(1.0 - t, 1e-4));

          final composited = Color.alphaBlend(mid, backdrop);
          expect(_c255(composited.r), inInclusiveRange(235, 247));
          expect(_c255(composited.g), inInclusiveRange(235, 247));
          expect(_c255(composited.b), inInclusiveRange(232, 246));
        }
      },
    );

    for (final tokens in [DaTokens.light, DaTokens.dark]) {
      test(
        'hover and well blend monotonically over ${tokens.brightness} surfaces',
        () {
          for (final backdrop in [
            tokens.canvas,
            tokens.surface,
            tokens.readingSurface,
          ]) {
            for (final (from, to) in [
              (tokens.hover, tokens.well),
              (tokens.well, tokens.hover),
            ]) {
              final start = Color.alphaBlend(from, backdrop);
              final end = Color.alphaBlend(to, backdrop);
              for (var frame = 0; frame <= 30; frame++) {
                final t = frame / 30;
                final mid = daLerpColorPremultiplied(from, to, t)!;
                final observed = Color.alphaBlend(mid, backdrop);
                // A premultiplied interpolation over a fixed surface must match
                // the linear path between the two composited endpoint colors.
                final expected = Color.lerp(start, end, t)!;
                expect(observed.r, closeTo(expected.r, 1 / 255));
                expect(observed.g, closeTo(expected.g, 1 / 255));
                expect(observed.b, closeTo(expected.b, 1 / 255));
              }
            }
          }
        },
      );
    }
  });

  group('DaBoxDecorationTween', () {
    test('interpolates solid Border <-> transparent without black flash', () {
      final amber = DaTokens.light.amber;
      final tween = DaBoxDecorationTween(
        begin: BoxDecoration(border: Border.all(color: amber, width: 1)),
        end: BoxDecoration(
          border: Border.all(color: Colors.transparent, width: 1),
        ),
      );
      final mid = tween.lerp(0.5)!;
      final topColor = (mid.border! as Border).top.color;
      expect(_c255(topColor.r), _c255(amber.r));
      expect(_c255(topColor.g), _c255(amber.g));
      expect(_c255(topColor.b), _c255(amber.b));
      expect(topColor.a, closeTo(0.5, 1e-4));
    });

    test('interpolates solid Border <-> null without black border flash', () {
      final amber = DaTokens.light.amber;
      final tween = DaBoxDecorationTween(
        begin: BoxDecoration(border: Border.all(color: amber, width: 1.5)),
        end: const BoxDecoration(),
      );
      final mid = tween.lerp(0.5)!;
      final topSide = (mid.border! as Border).top;
      expect(_c255(topSide.color.r), _c255(amber.r));
      expect(_c255(topSide.color.g), _c255(amber.g));
      expect(_c255(topSide.color.b), _c255(amber.b));
      expect(topSide.color.a, closeTo(amber.a, 1e-4));
      expect(topSide.width, closeTo(0.75, 1e-4));
    });
  });

  testWidgets(
    'DaAnimatedSurface renders single DecoratedBox and animates cleanly across peak samples',
    (tester) async {
      Widget buildSurface(Color color) => _wrap(
        Brightness.light,
        DaAnimatedSurface(
          key: const ValueKey('surface'),
          duration: DaMotion.fadeOverlay,
          curve: DaMotion.snappyCurve,
          width: 120,
          height: 34,
          decoration: BoxDecoration(
            color: color,
            borderRadius: DaTokens.light.borderRadiusFull,
          ),
        ),
      );

      await tester.pumpWidget(buildSurface(DaTokens.light.well));
      await tester.pumpAndSettle();

      final surface = find.byKey(const ValueKey('surface'));
      expect(
        find.descendant(of: surface, matching: find.byType(DecoratedBox)),
        findsOneWidget,
      );

      await tester.pumpWidget(buildSurface(Colors.transparent));
      const backdrop = Color(0xFFF7F7F6);
      for (final stepMs in <int>[15, 10, 15, 30]) {
        await tester.pump(Duration(milliseconds: stepMs));
        final box = tester.widget<DecoratedBox>(
          find.descendant(of: surface, matching: find.byType(DecoratedBox)),
        );
        final color = (box.decoration as BoxDecoration).color!;
        final composited = Color.alphaBlend(color, backdrop);
        expect(_c255(composited.r), greaterThanOrEqualTo(234));
        expect(_c255(composited.g), greaterThanOrEqualTo(234));
        expect(_c255(composited.b), greaterThanOrEqualTo(231));
      }
    },
  );
}
