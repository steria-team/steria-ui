import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';

void main() {
  testWidgets(
    'ResearchDesk animates with the same painter until Reduce Motion',
    (tester) async {
      final boundary = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: RepaintBoundary(
              key: boundary,
              child: const SizedBox(
                width: 280,
                child: ResearchDesk(stage: 'research'),
              ),
            ),
          ),
        ),
      );

      Future<Uint8List> pixels() async => (await tester.runAsync(() async {
        final box = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(boundary),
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

      final scene = find.descendant(
        of: find.byKey(boundary),
        matching: find.byType(CustomPaint),
      );
      final initialPaint = tester.widget<CustomPaint>(scene);
      final first = await pixels();
      for (var tick = 0; tick < 3; tick++) {
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.widget<CustomPaint>(scene), same(initialPaint));
      }
      expect(
        listEquals(first, await pixels()),
        isFalse,
        reason: 'The cat should move.',
      );

      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pump();
      final still = await pixels();
      await tester.pump(const Duration(milliseconds: 750));
      expect(
        listEquals(still, await pixels()),
        isTrue,
        reason: 'Reduce Motion should freeze the scene.',
      );
    },
  );
}
