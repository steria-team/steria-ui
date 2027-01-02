import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/map_home_art.dart';
import 'package:steriaf/bloc/suggest/suggest.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/city_sheet_shell.dart';
import 'package:steriaf/ui/widgets/map_home.dart';
import 'package:steriaf/ui/widgets/map_home_search.dart';
import 'package:steriaf/ui/widgets/map_contour_layer.dart';
import 'package:steriaf/ui/widgets/steria_sheet.dart';

import 'launch.dart';
import 'map_tab_test.dart' show samui, featureId, jsonResponse;

final _catalog = {
  'cities': [
    City.spb.toJson(),
    {...samui, 'building_research_enabled': true},
  ],
};
Finder _key(String key) => find.byKey(ValueKey(key));

class _Scenario {
  final requests = <http.Request>[];
  final detail = Completer<http.Response>();

  Future<void> run(
    WidgetTester tester,
    Future<void> Function() verify, {
    String design = 'glass',
    double width = 390,
    bool motion = true,
    bool enabled = true,
    bool legacy = false,
    bool withGeometry = false,
    bool fetchDistantGeometry = false,
    bool savedBuildingCamera = false,
  }) async {
    BuiltInMapCachingProvider.getOrCreateInstance(
      cacheDirectory: '.dart_tool/map_home_test_tiles',
      readOnly: true,
    );
    SharedPreferences.setMockInitialValues({
      'location.cities': jsonEncode(_catalog),
      'location.enabled': enabled,
      'location.city': legacy ? 'spb' : 'samui',
      'appearance.design': design,
      'appearance.mapHome': true,
      'appearance.mapStyle': 'osm',
      'appearance.animations': motion,
    });
    await http.runWithClient(
      () async {
        await launch(
          tester,
          loadCities: true,
          width: width,
          wrap: savedBuildingCamera
              ? (child) => Builder(
                  builder: (context) {
                    context.read<CityCubit>().rememberMapPosition(
                      'samui',
                      9.46585,
                      100.0454,
                      16.8,
                    );
                    return child;
                  },
                )
              : null,
        );
        await verify();
        expect(requests.where((r) => r.method == 'POST'), isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
      () => MockClient((r) async {
        requests.add(r);
        switch (r.url.path) {
          case '/v1/cities':
            return jsonResponse(_catalog);
          case '/v1/map/features':
            final distant = fetchDistantGeometry && detail.isCompleted;
            final lon = distant ? 100.08 : 100.0454;
            final lat = distant ? 9.51 : 9.46585;
            return jsonResponse({
              'type': 'FeatureCollection',
              'features': [
                if (withGeometry || distant)
                  {
                    'type': 'Feature',
                    'id': featureId,
                    'properties': {
                      'name': 'Отель',
                      'source': 'fixture',
                      'has_meaningful_info': true,
                    },
                    'geometry': {
                      'type': 'Polygon',
                      'coordinates': [
                        [
                          [lon - .0002, lat - .00015],
                          [lon + .0002, lat - .00015],
                          [lon + .0002, lat + .00015],
                          [lon - .0002, lat + .00015],
                          [lon - .0002, lat - .00015],
                        ],
                      ],
                    },
                  },
              ],
            });
          case '/v1/house':
            return jsonResponse({
              'r_name': 'Дом на Невском',
              'r_adress': 'Невский, 1',
              if (r.url.queryParameters['address'] != 'Старый дом') ...{
                'lat': 59.931,
                'lon': 30.32,
              },
            });
          case '/v1/suggest':
            return jsonResponse({
              'suggestions': [
                {
                  'city_id': legacy ? 'spb' : 'samui',
                  'feature_id': legacy ? 'spb-osm-way-102305449' : featureId,
                  'type': 'house',
                  'title': 'Дом на острове',
                  'subtitle': 'Пляж, 11',
                  'query': legacy ? 'Невский, 1' : 'Пляж, 11',
                },
              ],
            });
          case '/v1/feature/$featureId':
            return detail.future;
          default:
            return http.Response('', 404);
        }
      }),
    );
  }

  void respond({double lat = 9.51}) => detail.complete(
    jsonResponse({
      'city': 'samui',
      'id': featureId,
      'name': 'Дом на острове',
      'address': 'Пляж, 11',
      'lat': lat,
      'lon': 100.08,
      'sources': [],
    }),
  );
}

Future<void> _tap(WidgetTester tester, String id) async {
  await tester.tap(_key(id));
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester) async {
  await tester.enterText(find.byType(EditableText), 'остров');
  await tester.pump(SuggestCubit.pause);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Дом на острове').first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 180));
}

void main() {
  test(
    'new home is opt-in, persisted, with independent explicit map style',
    () async {
      SharedPreferences.setMockInitialValues({
        'appearance.mapHome': 'invalid',
        'appearance.mapStyle': 77,
      });
      final c = await AppearanceCubit.load();
      expect(c.state.mapHome, isFalse);
      expect(c.state.mapStyle, SteriaMapStyle.osm);
      await c.setMapHome(true);
      await c.setMapHome(true);
      final restored = await AppearanceCubit.load();
      expect(restored.state.mapHome, isTrue);
      expect(restored.state.mapStyle, SteriaMapStyle.calm);
      await restored.setMapHome(false);
      expect(restored.state.mapStyle, SteriaMapStyle.osm);
      await restored.setMapStyle(SteriaMapStyle.plan);
      await restored.setMapHome(true);
      expect(
        (await AppearanceCubit.load()).state.mapStyle,
        SteriaMapStyle.plan,
      );
      await restored.setMapHome(false);
      expect(restored.state.mapStyle, SteriaMapStyle.plan);
      for (var i = 0; i < 2; i++) {
        await restored.setHomeMarkers(MapHomeMarkers.photos);
        await restored.setHomeLabels(false);
        await restored.setHomePhotosOnly(true);
      }
      final loaded = await AppearanceCubit.load();
      expect(loaded.state, restored.state);
      await loaded.close();
      await restored.close();
      await c.close();
    },
  );
  testWidgets('no catalogue keeps original home available', (tester) async {
    await _Scenario().run(tester, () async {
      expect(find.byType(MapHome), findsNothing);
      expect(find.byType(GlassTabBar), findsOneWidget);
    }, enabled: false);
  });
  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design restores exact sign-in result, ignores requests from old tab',
      (tester) async {
        await _Scenario().run(
          tester,
          () async {
            final bloc = tester.element(find.byType(MapHome)).read<HouseBloc>();
            final page = find.byType(
              design == 'glass' ? GlassHousePage : HousePage,
            );
            bloc.add(SearchHouseEvent('Старый дом'));
            await tester.pumpAndSettle();
            expect(page, findsNothing);
            bloc.add(SearchHouseEvent('Невский, 1', allowEntry: false));
            await tester.pumpAndSettle();
            expect(page, findsOneWidget);
          },
          legacy: true,
          design: design,
        );
      },
    );
    testWidgets(
      '$design starts on map, filters, zoom and switch restore tabs',
      (tester) async {
        await _Scenario().run(tester, () async {
          final tabs = find.byType(
            design == 'glass' ? GlassTabBar : BottomNavigationBar,
          );
          expect(tabs, findsNothing);
          expect(find.byType(CityMapPage), findsOneWidget);
          final map = tester
              .widget<FlutterMap>(find.byType(FlutterMap))
              .mapController!;
          final start = map.camera.zoom;
          await _tap(tester, 'map-zoom-in');
          expect(map.camera.zoom, greaterThan(start));
          await _tap(tester, 'map-zoom-out');
          expect(map.camera.zoom, closeTo(start, .001));
          await _tap(tester, 'map-home-filters');
          expect(find.text('Фильтры'), findsOneWidget);
          expect(_key('map-home-search'), findsNothing);
          await _tap(tester, 'map-home-filter-close');
          expect(_key('map-home-search'), findsOneWidget);
          await _tap(tester, 'map-home-account');
          await _tap(tester, 'map-home-switch');
          expect(tabs, findsOneWidget);
          expect(find.byType(MapHome), findsNothing);
          await tester.tap(
            find.descendant(of: tabs, matching: find.text('Настройки')),
          );
          await tester.pumpAndSettle();
          await tester.ensureVisible(_key('map-home-switch'));
          await tester.pumpAndSettle();
          await _tap(tester, 'map-home-switch');
          expect(tabs, findsNothing);
          expect(_key('map-home-account'), findsOneWidget);
        }, design: design);
      },
    );
    testWidgets(
      '$design exact result outside loaded tiles opens existing sheet and moves camera',
      (tester) async {
        final s = _Scenario();
        await s.run(
          tester,
          () async {
            final map = tester
                .widget<FlutterMap>(find.byType(FlutterMap))
                .mapController!;
            if (design == 'glass') s.respond();
            await _choose(tester);
            if (design == 'classic') {
              await tester.pump(const Duration(seconds: 1));
              s.respond();
            }
            await tester.pumpAndSettle();
            final building = CitySheetScope.maybeOf(
              tester.element(find.byType(CityMapPage)),
            )!.coordinator.building!;
            expect(building.current!.seed.featureId, featureId);
            expect(building.sheet.detent, SteriaSheetDetent.medium);
            expect(_key('map-preview-details'), findsOneWidget);
            expect(_key('map-home-search'), findsNothing);
            expect(map.camera.center.longitude, closeTo(100.08, .00001));
            await tester.pump(const Duration(milliseconds: 450));
            await tester.pumpAndSettle();
            expect(
              tester
                  .widget<MapContourLayer>(find.byType(MapContourLayer))
                  .polygons
                  .single
                  .hitValue,
              featureId,
            );
            expect(_key('map-selected-pin'), findsOneWidget);
            expect(
              tester.getCenter(_key('map-selected-pin')).dy,
              lessThan(410),
            );
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
            expect(_key('map-home-search'), findsOneWidget);
            expect(_key('map-selected-pin'), findsNothing);
            await tester.tap(find.byType(EditableText));
            await tester.pumpAndSettle();
            expect(find.text('Недавние'), findsOneWidget);
            await tester.tap(_key('recent-$featureId'));
            await tester.pumpAndSettle();
            expect(_key('map-preview-details'), findsOneWidget);
            expect(
              s.requests.where((r) => r.url.path == '/v1/feature/$featureId'),
              hasLength(1),
            );
          },
          design: design,
          motion: design == 'glass',
          fetchDistantGeometry: true,
        );
      },
    );
  }
  testWidgets(
    'Petersburg address and illustrated result use existing sheet without a contour lookup',
    (tester) async {
      final s = _Scenario();
      await s.run(tester, () async {
        await tester.enterText(find.byType(EditableText), 'Невский');
        await tester.pump(SuggestCubit.pause);
        await tester.pumpAndSettle();
        expect(find.byType(MapHomeDrawing), findsOneWidget);
        await tester.tap(find.text('Дом на острове'));
        await tester.pumpAndSettle();
        expect(_key('map-preview-details'), findsOneWidget);
        expect(_key('map-selected-pin'), findsOneWidget);
        expect(
          s.requests.where((r) => r.url.path.startsWith('/v1/feature/')),
          isEmpty,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText), 'Старый дом');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(find.byType(GlassHousePage), findsOneWidget);
      }, legacy: true);
    },
  );
  testWidgets(
    'map icons dismiss a city sheet before opening the original building card',
    (tester) async {
      final s = _Scenario()..respond();
      await s.run(
        tester,
        () async {
          await tester.pump(const Duration(milliseconds: 450));
          await tester.pumpAndSettle();
          final buildingIcon = find.descendant(
            of: _key('map-home-marker-samui-$featureId'),
            matching: find.byType(MapHomeDrawing),
          );
          expect(buildingIcon, findsOneWidget);
          await _tap(tester, 'city-selector');
          await tester.tap(buildingIcon);
          await tester.pumpAndSettle();
          expect(_key('city-picker-list'), findsNothing);
          expect(_key('map-preview-details'), findsNothing);
          await tester.tap(buildingIcon);
          await tester.pumpAndSettle();
          expect(_key('map-preview-details'), findsOneWidget);
          expect(_key('map-selected-pin'), findsOneWidget);
        },
        withGeometry: true,
        savedBuildingCamera: true,
        width: 680,
      );
    },
  );
  testWidgets('manual zoom takes priority over a pending camera move', (
    tester,
  ) async {
    final s = _Scenario();
    await s.run(tester, () async {
      final search = tester.widget<MapHomeSearch>(find.byType(MapHomeSearch));
      await _tap(tester, 'city-selector');
      search.onSelected(
        const HouseData(
          name: 'Запоздавший ответ',
          address: '',
          cityId: 'samui',
          featureId: featureId,
        ),
      );
      expect(_key('map-preview-details'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      final map = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!;
      final start = map.camera.center;
      await _choose(tester);
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(188, 145),
          scrollDelta: Offset(0, 10),
        ),
      );
      s.respond();
      await tester.pumpAndSettle();
      expect(map.camera.center.longitude, closeTo(start.longitude, .001));
    });
  });
  testWidgets('outside-city detail cannot move the camera', (tester) async {
    final s = _Scenario()..respond(lat: 59.94);
    await s.run(tester, () async {
      final map = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!;
      final start = map.camera.center;
      await _choose(tester);
      await tester.pumpAndSettle();
      expect(_key('map-selected-pin'), findsNothing);
      expect(map.camera.center, start);
    });
  });
  for (final motion in [true, false]) {
    testWidgets(
      'accuracy moves below city rows with stable heights, motion=$motion',
      (tester) async {
        await _Scenario().run(
          tester,
          () async {
            await _tap(tester, 'city-selector');
            final thumb = _key('map-home-accuracy-thumb');
            final track = _key('city-accuracy-segments');
            final before = tester.getRect(track);
            expect(
              before.top,
              greaterThan(tester.getBottomLeft(_key('city-row-samui')).dy),
            );
            final x = tester.getTopLeft(thumb).dx;
            await tester.tap(_key('city-segment-strict'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 60));
            final mid = tester.getTopLeft(thumb).dx;
            await tester.pumpAndSettle();
            final end = tester.getTopLeft(thumb).dx;
            expect(end, lessThan(x));
            if (motion) {
              expect(mid, inExclusiveRange(end, x));
            } else {
              expect(mid, end);
            }
            await _tap(tester, 'city-segment-expanded');
            expect(tester.getRect(track), before);
            expect(
              tester.element(track).read<CityCubit>().accuracy,
              ResearchAccuracy.expanded,
            );
            await _tap(tester, 'city-row-spb');
            expect(
              tester.widget<CityMapPage>(find.byType(CityMapPage)).city.id,
              'spb',
            );
            expect(_key('map-home-search'), findsOneWidget);
          },
          width: 680,
          motion: motion,
        );
      },
    );
  }
  testWidgets('compact city list and late response after close', (
    tester,
  ) async {
    final s = _Scenario();
    await s.run(tester, () async {
      await _tap(tester, 'city-selector');
      await _tap(tester, 'city-accuracy-strict');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      final map = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!;
      final start = map.camera.center;
      await _choose(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      s.respond();
      await tester.pumpAndSettle();
      expect(map.camera.center, start);
      expect(_key('map-selected-pin'), findsNothing);
    }, width: 320);
  });
}
