import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/widgets/city_controls.dart';
import 'package:steriaf/ui/widgets/steria_sheet.dart';
import 'metropolises_test.dart' as data;
import 'steria_sheet_test.dart' as fixture;

const _layout = SteriaSheetLayout(available: 760, compactHeight: 98, mediumHeight: 400, compactBottom: 90);

void main() {
  for (final glass in [true, false]) {
    testWidgets('the content changes under the finger, not after it, glass=$glass', (tester) async {
      SharedPreferences.setMockInitialValues({
        'location.cities': jsonEncode(data.catalog(metro: false)), 'location.city': 'spb',
      });
      final cubit = await CityCubit.load();
      addTearDown(cubit.close);
      final controller = SteriaSheetController();
      addTearDown(controller.dispose);
      var builds = 0;
      await fixture.mount(tester, glass: glass, dark: false, reduced: false,
        child: SteriaSheetHost(controller: controller, maxHeight: _layout.available, layout: _layout,
          cityMockup: true, builder: (context, scroll) {
            builds++;
            return CitySheetContent(controller: controller, layout: _layout, cities: cubit.cities,
              cubit: cubit, scroll: scroll, onChoose: (_) {});
          }));
      final row = find.byKey(const ValueKey('city-compact-row'));
      final list = find.byKey(const ValueKey('city-picker-list'));
      double opacity(Finder part) => tester.widget<FadeTransition>(
        find.ancestor(of: part, matching: find.byType(FadeTransition)).first).opacity.value;

      // Rising from the bottom edge, the sheet already shows its list.
      controller.showMedium();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(list, findsOneWidget);
      expect(opacity(list), 1);
      expect(row, findsNothing);
      await tester.pumpAndSettle();

      controller.showCompact();
      await tester.pumpAndSettle();
      expect(row, findsOneWidget);
      expect(list, findsNothing);

      final before = builds;
      final grip = await tester.startGesture(tester.getCenter(find.byKey(fixture.detentKey)), kind: PointerDeviceKind.touch);
      final travel = (_layout.fraction(SteriaSheetDetent.medium) - _layout.fraction(SteriaSheetDetent.compact)) * 760;
      await grip.moveBy(const Offset(0, -20));
      for (var i = 0; i < 10; i++) {
        await grip.moveBy(Offset(0, -(travel * .28 - 20) / 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      // Still the short position, but both contents follow the real height.
      expect(controller.detent, SteriaSheetDetent.compact);
      expect(opacity(row), inExclusiveRange(0, 1));
      expect(opacity(list), inExclusiveRange(0, 1));
      for (var i = 0; i < 10; i++) {
        await grip.moveBy(Offset(0, -travel * .06));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(row.hitTestable(), findsNothing);
      expect(opacity(list), 1);
      expect(builds, before, reason: 'a frame of the movement builds no content');
      await grip.up();
      await tester.pumpAndSettle();
      expect(controller.detent, SteriaSheetDetent.medium);
      expect(row, findsNothing);

      controller.showFull();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final card = find.byKey(const ValueKey('city-coverage-card'));
      if (card.evaluate().isNotEmpty) expect(opacity(card), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('the short sheet leaves as a whole, it is not squeezed', (tester) async {
    final controller = SteriaSheetController();
    addTearDown(controller.dispose);
    await fixture.mount(tester, glass: true, dark: true, reduced: false,
      child: SteriaSheetHost(controller: controller, maxHeight: _layout.available, layout: _layout,
        cityMockup: true, builder: (_, _) => const SizedBox.expand(key: fixture.bodyKey)));
    controller.showCompact();
    await tester.pumpAndSettle();
    final rest = tester.getRect(find.byKey(fixture.bodyKey));
    controller.dismiss();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final leaving = tester.getRect(find.byKey(fixture.bodyKey));
    expect(leaving.size, rest.size);
    expect(leaving.top, greaterThan(rest.top + 5));
    await tester.pumpAndSettle();
    expect(find.byKey(fixture.bodyKey), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
