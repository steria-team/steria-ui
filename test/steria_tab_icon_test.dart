import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/ui/widgets/motion_settings.dart';
import 'package:steriaf/ui/widgets/steria_tab_icon.dart';

const _frameKey = ValueKey('icon-frame');

Future<void> _show(
  WidgetTester tester, {
  SteriaTabIconKind kind = SteriaTabIconKind.search,
  bool selected = false,
  int replayToken = 0,
  bool reduced = false,
  double size = 25,
  Color color = const Color(0xFF0068D9),
}) => tester.pumpWidget(
  WidgetsApp(
    color: const Color(0xFF000000),
    builder: (context, child) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: Center(
        child: RepaintBoundary(
          key: _frameKey,
          child: SteriaTabIcon(
            kind: kind,
            selected: selected,
            color: color,
            size: size,
            replayToken: replayToken,
          ),
        ),
      ),
    ),
  ),
);

Future<Uint8List> _pixels(WidgetTester tester) async =>
    (await tester.runAsync(() async {
      final box = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(_frameKey),
      );
      final image = await box.toImage();
      try {
        return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
            .buffer
            .asUint8List();
      } finally {
        image.dispose();
      }
    }))!;

void _expectInkInsideBounds(Uint8List pixels, int side) {
  var ink = 0;
  for (var y = 0; y < side; y++) {
    for (var x = 0; x < side; x++) {
      final alpha = pixels[(y * side + x) * 4 + 3];
      ink += alpha;
      if (x == 0 || y == 0 || x == side - 1 || y == side - 1) {
        expect(alpha, 0, reason: 'The animated stroke must not be clipped.');
      }
    }
  }
  expect(ink, greaterThan(0), reason: 'The icon must actually paint.');
}

void main() {
  for (final kind in SteriaTabIconKind.values) {
    testWidgets('$kind mounts without an entrance or idle animation', (
      tester,
    ) async {
      await _show(tester, kind: kind, selected: true);
      final initial = await _pixels(tester);
      _expectInkInsideBounds(initial, 25);
      await tester.pump(const Duration(seconds: 1));
      expect(await _pixels(tester), orderedEquals(initial));
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    });

    for (final size in [25.0, 45.0]) {
      testWidgets('$kind animates once, inside its $size px bounds', (
        tester,
      ) async {
        await _show(tester, kind: kind, size: size);
        final initial = await _pixels(tester);
        await _show(tester, kind: kind, size: size, selected: true);
        final scene = find.descendant(
          of: find.byType(SteriaTabIcon),
          matching: find.byType(CustomPaint),
        );
        final paint = tester.widget<CustomPaint>(scene);
        var changed = false;
        for (var tick = 0; tick < 12; tick++) {
          await tester.pump(const Duration(milliseconds: 30));
          final pixels = await _pixels(tester);
          changed |= !listEquals(initial, pixels);
          _expectInkInsideBounds(pixels, size.toInt());
          expect(
            tester.widget<CustomPaint>(scene),
            same(paint),
            reason: 'Each tick repaints the icon without rebuilding widgets.',
          );
        }
        expect(changed, isTrue);
        final settled = await _pixels(tester);
        await tester.pump(const Duration(seconds: 1));
        expect(await _pixels(tester), orderedEquals(settled));
        expect(tester.binding.hasScheduledFrame, isFalse);

        // All accents end at the exact original pose, including the gear's
        // next identical tooth. Reselection must not accumulate deformation.
        expect(settled, orderedEquals(initial));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      '$kind replays only an explicit reselect and cancels on leave',
      (tester) async {
        await _show(tester, kind: kind, selected: true);
        final rest = await _pixels(tester);
        await _show(tester, kind: kind, selected: true, replayToken: 1);
        await tester.pump(const Duration(milliseconds: 60));
        expect(listEquals(rest, await _pixels(tester)), isFalse);
        // A normal parent rebuild leaves the current accent running.
        await _show(tester, kind: kind, selected: true, replayToken: 1);
        await tester.pump(const Duration(milliseconds: 30));
        expect(listEquals(rest, await _pixels(tester)), isFalse);
        await _show(tester, kind: kind, replayToken: 1);
        expect(await _pixels(tester), orderedEquals(rest));
        await tester.pump(const Duration(seconds: 1));
        expect(tester.binding.hasScheduledFrame, isFalse);
        // A replay token for an inactive icon never starts a hidden animation.
        await _show(tester, kind: kind, replayToken: 2);
        await tester.pump(const Duration(milliseconds: 100));
        expect(await _pixels(tester), orderedEquals(rest));
        expect(tester.binding.hasScheduledFrame, isFalse);
        for (var token = 3; token < 6; token++) {
          await _show(tester, kind: kind, selected: true, replayToken: token);
          await tester.pump(const Duration(milliseconds: 30));
        }
        await tester.pump(const Duration(milliseconds: 360));
        expect(await _pixels(tester), orderedEquals(rest));
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );

    testWidgets(
      '$kind reduced motion blocks, interrupts, and does not replay',
      (tester) async {
        await _show(tester, kind: kind, reduced: true);
        final rest = await _pixels(tester);
        await _show(tester, kind: kind, selected: true, reduced: true);
        await tester.pump(const Duration(milliseconds: 100));
        expect(await _pixels(tester), orderedEquals(rest));
        await _show(
          tester,
          kind: kind,
          selected: true,
          reduced: true,
          replayToken: 1,
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(await _pixels(tester), orderedEquals(rest));
        expect(tester.binding.hasScheduledFrame, isFalse);
        await _show(tester, kind: kind, selected: true, replayToken: 1);
        await tester.pump(const Duration(milliseconds: 100));
        expect(await _pixels(tester), orderedEquals(rest));
        await _show(tester, kind: kind, selected: true, replayToken: 2);
        await tester.pump(const Duration(milliseconds: 60));
        expect(listEquals(rest, await _pixels(tester)), isFalse);
        await _show(
          tester,
          kind: kind,
          selected: true,
          reduced: true,
          replayToken: 2,
        );
        expect(await _pixels(tester), orderedEquals(rest));
        await tester.pump(const Duration(seconds: 1));
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );
  }

  testWidgets('replacement, recoloring and disposal stay stable', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _show(tester, selected: true);
    await _show(tester, selected: true, replayToken: 1);
    await tester.pump(const Duration(milliseconds: 60));
    await _show(
      tester,
      kind: SteriaTabIconKind.map,
      selected: true,
      replayToken: 1,
      color: const Color(0xFF4DA3FF),
    );
    final blue = await _pixels(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(await _pixels(tester), orderedEquals(blue));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await _show(
      tester,
      kind: SteriaTabIconKind.map,
      selected: true,
      replayToken: 1,
      color: const Color(0xFFFFFFFF),
    );
    expect(listEquals(blue, await _pixels(tester)), isFalse);
    await _show(
      tester,
      kind: SteriaTabIconKind.map,
      selected: true,
      replayToken: 2,
    );
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('the actual app motion preference and OS setting both win', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final appearance = AppearanceCubit();
    addTearDown(appearance.close);
    var token = 0;
    late StateSetter change;
    await tester.pumpWidget(
      BlocProvider.value(
        value: appearance,
        child: WidgetsApp(
          color: const Color(0xFF000000),
          builder: (context, child) => MotionScope(
            child: Center(
              child: RepaintBoundary(
                key: _frameKey,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    change = setState;
                    return SteriaTabIcon(
                      kind: SteriaTabIconKind.search,
                      selected: true,
                      color: const Color(0xFF2196F3),
                      replayToken: token,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final rest = await _pixels(tester);
    await appearance.setAnimations(false);
    change(() => token++);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(await _pixels(tester), orderedEquals(rest));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await appearance.setAnimations(true);
    change(() => token++);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(await _pixels(tester), orderedEquals(rest));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
