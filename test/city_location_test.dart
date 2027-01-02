import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/city_controls.dart';
import 'package:steriaf/ui/widgets/city_location_icon.dart';
import 'package:steriaf/ui/widgets/city_sheet_shell.dart';
import 'package:steriaf/ui/widgets/map_geo_scope.dart';
import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'package:steriaf/ui/widgets/steria_sheet.dart';

import 'nyc_manhattan_test.dart' as data;

const _label = 'Определить мой город';
Finder _key(String value) => find.byKey(ValueKey(value));

Future<CitySheetCoordinator> _open(
  WidgetTester tester, {
  bool mapHome = true,
  bool glass = true,
  bool small = false,
  VoidCallback? detect,
  VoidCallback? onDetectCity,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = small
      ? const Size(320, 640)
      : const Size(384, 788);
  addTearDown(tester.view.reset);
  final catalog = data.catalog();
  (catalog['cities'] as List).first['building_research_enabled'] = true;
  SharedPreferences.setMockInitialValues({
    'location.cities': jsonEncode(catalog),
  });
  final cities = await CityCubit.load();
  addTearDown(cities.close);
  final brightness = small ? Brightness.dark : Brightness.light;
  final shell = CitySheetShell(
    mapHome: mapHome,
    onDetectCity: onDetectCity,
    tabBar: const SizedBox.shrink(),
    tabBottom: 0,
    body: const SizedBox.expand(key: ValueKey('underlay')),
  );
  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider.value(value: cities),
        BlocProvider(create: (_) => NavigatorBloc()),
        BlocProvider(create: (_) => AppearanceCubit()),
        BlocProvider(create: (_) => HouseBloc()),
      ],
      child: MaterialApp(
        theme: glass
            ? glassThemeData(brightness)
            : withClassicResponse(ThemeData(brightness: brightness)),
        home: MediaQuery(
          data: MediaQueryData.fromView(tester.view).copyWith(
            disableAnimations: small,
            textScaler: TextScaler.linear(small ? 1.65 : 1),
          ),
          child: Scaffold(
            body: detect == null
                ? shell
                : MapGeoScope(detectCity: detect, child: shell),
          ),
        ),
      ),
    ),
  );
  final coordinator = CitySheetScope.maybeOf(tester.element(_key('underlay')))!
      .coordinator;
  coordinator.open();
  await tester.pumpAndSettle();
  return coordinator;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final loader = FontLoader('Roboto');
    final sdk = Platform.environment['FLUTTER_ROOT'];
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      final font = File(
        '$sdk/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf',
      );
      loader.addFont(
        font.readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
      );
    }
    await loader.load();
  });

  for (final glass in [true, false]) {
    testWidgets(
      'map home delegates detection and keeps manual choice, glass=$glass',
      (tester) async {
        var calls = 0;
        final coordinator = await _open(
          tester,
          glass: glass,
          detect: () => calls++,
        );
        final action = _key('city-detect');
        final cities = tester.element(action).read<CityCubit>();
        expect(calls, 0);
        expect(find.bySemanticsLabel(_label), findsOneWidget);
        expect(
          tester.getSemantics(action),
          matchesSemantics(
            isButton: true,
            hasEnabledState: true,
            isEnabled: true,
            isFocusable: true,
            hasFocusAction: true,
            hasTapAction: true,
            label: _label,
          ),
        );
        final rect = tester.getRect(action);
        expect(rect.height, 52);
        expect(rect.top - tester.getBottomLeft(find.text('Город')).dy, 14);
        expect(tester.getTopLeft(_key('city-list-card')).dy - rect.bottom, 16);
        expect(find.byType(CityLocationIcon), findsNWidgets(5));
        for (final city in cities.cities) {
          final row = _key('city-row-${city.id}');
          final icon = find.descendant(
            of: row,
            matching: find.byType(CityLocationIcon),
          );
          expect(tester.widget<CityLocationIcon>(icon).cityId, city.id);
          expect(tester.getSize(icon), const Size(32, 26));
          expect(tester.getSize(row).height, 48);
          expect(
            tester.getRect(icon).right,
            lessThan(tester.getRect(find.text(city.name)).left),
          );
        }
        await tester.tap(find.text(_label));
        await tester.pumpAndSettle();
        expect(calls, 1);
        expect(cities.state.id, 'spb');
        expect(coordinator.sheet.detent, SteriaSheetDetent.medium);
        coordinator.sheet.showFull();
        await tester.pumpAndSettle();
        expect(action.hitTestable(), findsOneWidget);
        await tester.tap(_key('city-row-samui'));
        await tester.pumpAndSettle();
        expect(cities.state.id, 'samui');
        expect(coordinator.active, isFalse);
        expect(calls, 1);
      },
    );

    testWidgets('320pt, large text, dark, reduced motion, glass=$glass', (
      tester,
    ) async {
      var calls = 0;
      final coordinator = await _open(
        tester,
        small: true,
        glass: glass,
        detect: () => calls++,
      );
      coordinator.sheet.showCompact();
      await tester.pumpAndSettle();
      expect(_key('city-compact-spb'), findsOneWidget);
      expect(find.text(_label), findsNothing);
      expect(find.byType(CityLocationIcon), findsNothing);
      coordinator.sheet.showFull();
      await tester.pumpAndSettle();
      final action = _key('city-detect');
      expect(tester.getSize(action).height, greaterThanOrEqualTo(52));
      await tester.drag(action, const Offset(0, -100));
      await tester.pumpAndSettle();
      expect(calls, 0);
      await tester.ensureVisible(_key('city-row-nyc'));
      await tester.pumpAndSettle();
      expect(_key('city-row-nyc').hitTestable(), findsOneWidget);
      await tester.scrollUntilVisible(action, -120);
      await tester.pumpAndSettle();
      Focus.of(tester.element(find.text(_label))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(coordinator.sheet.detent, SteriaSheetDetent.full);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the shell owns dismissal and accepts detection only once', (
    tester,
  ) async {
    var calls = 0;
    final coordinator = await _open(tester, onDetectCity: () => calls++);
    final explanation = find.text(
      cityAccuracyExplanation(ResearchAccuracy.balanced),
    );
    expect(
      tester.getBottomLeft(explanation).dy,
      lessThanOrEqualTo(tester.getBottomLeft(_key('city-picker-list')).dy),
    );
    await tester.tap(find.text(_label));
    await tester.tap(find.text(_label));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(coordinator.active, isFalse);
  });

  testWidgets('no detection action without a scope', (tester) async {
    await _open(tester);
    expect(find.text(_label), findsNothing);
    expect(find.byType(CityLocationIcon), findsNWidgets(5));
  });

  testWidgets('ordinary picker ignores a surrounding geo scope', (
    tester,
  ) async {
    await _open(
      tester,
      mapHome: false,
      detect: () => fail('unexpected detection'),
    );
    expect(find.text(_label), findsNothing);
    expect(find.byType(CityLocationIcon), findsNothing);
    expect(_key('city-row-spb'), findsOneWidget);
  });
}
