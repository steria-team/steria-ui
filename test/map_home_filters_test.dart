import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/map/map_filter_model.dart';
import 'package:steriaf/ui/widgets/map_filter_controls.dart';
import 'package:steriaf/ui/widgets/map_home_filters.dart';

MapFilterSnapshot _snapshot(bool home, {bool dark = false}) =>
    MapFilterSnapshot(
      selection: const MapFilterSelection.empty(),
      counts: const MapFilterCounts(withInfo: 2, outlines: 4, unknown: 1),
      style: SteriaMapStyle.calm,
      dark: dark,
      truncated: true,
      canList: true,
      mapHome: home,
    );
void main() {
  test('presentation choices survive restart; photo visibility is separate from city filters', () async {
    SharedPreferences.setMockInitialValues({
      'appearance.homeMarkers': 'invalid',
      'appearance.homePhotosOnly': 'true',
    });
    final cubit = await AppearanceCubit.load();
    addTearDown(cubit.close);
    expect(cubit.state.homeMarkers, MapHomeMarkers.illustrations);
    expect(cubit.state.homePhotosOnly, isFalse);
    await cubit.setMapHome(true);
    await cubit.setHomePhotosOnly(true);
    await cubit.setHomePhotosOnly(true);
    await cubit.setHomeLabels(false);
    await cubit.setHomeLabels(false);
    await cubit.setHomeMarkers(MapHomeMarkers.photos);
    await cubit.setHomeMarkers(MapHomeMarkers.photos);
    final restored = await AppearanceCubit.load();
    addTearDown(restored.close);
    expect(restored.state, cubit.state);
    expect(restored.state.homePhotosOnly, isTrue);
    expect(restored.state.homeLabels, isFalse);
    expect(restored.state.homeMarkers, MapHomeMarkers.photos);
    expect(_snapshot(true), isNot(_snapshot(false)));
    expect(_snapshot(true).hashCode, _snapshot(true).hashCode);
  });
  testWidgets('independent legacy sheets need no appearance provider', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: MapHomeFilters()));
    expect(find.text('Тема карты'), findsNothing);
  });
  for (final dark in [false, true]) {
    testWidgets(
      'home filters, saved styles, semantic switches and list, dark=$dark',
      (tester) async {
        final cubit = AppearanceCubit();
        addTearDown(cubit.close);
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        final toggled = <MapInfoCategory>[];
        int closed = 0, listed = 0, reset = 0;
        final session = MapFilterSheetSession(
          _snapshot(true, dark: dark),
          cityId: 'spb',
          onToggle: toggled.add,
          onReset: () => reset++,
          onList: () => listed++,
          onShow: () => closed++,
          onClosed: () {},
        );
        addTearDown(session.dispose);
        final scale = dark ? 1.7 : 1.0;
        await tester.pumpWidget(
          BlocProvider.value(
            value: cubit,
            child: MaterialApp(
              theme: dark ? ThemeData.dark() : ThemeData.light(),
              home: Scaffold(
                body: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: SizedBox(
                    width: dark ? 320 : 390,
                    height: 560,
                    child: MapFilterSheetPanel(
                      session: session,
                      scroll: scroll,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final body = find.byType(MapHomeFilters);
        final layout = mapFilterSheetLayout(
          tester.element(body),
          session.value,
          available: 800,
          tabBottom: 0,
          safeBottom: 24,
        );
        expect(layout.mediumLimit, .76);
        expect(find.text('Фильтры'), findsOneWidget);
        expect(find.text('Показать: 7'), findsOneWidget);
        expect(
          find.text('Загружены не все здания, приблизьте карту'),
          findsOneWidget,
        );
        Future<void> tap(String key) async {
          final w = find.byKey(ValueKey(key));
          await tester.ensureVisible(w);
          await tester.pumpAndSettle();
          await tester.tap(w);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        await tap('map-home-filter-close');
        for (final style in SteriaMapStyle.values) {
          await tap('map-home-style-${style.name}');
          expect(cubit.state.mapStyle, style);
        }
        await tap('map-home-markers-photos');
        expect(cubit.state.homeMarkers, MapHomeMarkers.photos);
        await tap('map-home-labels');
        await tap('map-home-photos-only');
        expect(cubit.state.homeLabels, isFalse);
        expect(cubit.state.homePhotosOnly, isTrue);
        await tap('map-home-markers-none');
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const ValueKey('map-home-labels')),
              )
              .onChanged,
          isNull,
        );
        await tap('map-home-markers-illustrations');
        await tap('map-filter-switch-outlines');
        expect(toggled, [MapInfoCategory.outlines]);
        await tap('map-loaded-objects');
        expect(listed, 1);
        await tap('map-filter-reset');
        expect(reset, 1);
        await tap('map-filter-show');
        expect(closed, 2);
        session.value = _snapshot(false);
        await tester.pumpAndSettle();
        expect(find.byType(MapHomeFilters), findsNothing);
        expect(find.text('Фильтры'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('map-home-filter-close')),
          findsNothing,
        );
      },
    );
  }
}
