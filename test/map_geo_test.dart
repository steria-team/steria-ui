import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/map/geo_location.dart';
import 'package:steriaf/bloc/map/geo_nearby.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/city_sheet_shell.dart';
import 'package:steriaf/ui/widgets/map_geo_controller.dart';
import 'package:steriaf/ui/widgets/map_geo_panel.dart';

import 'launch.dart';
import 'nyc_manhattan_test.dart' as world;
import 'map_tab_test.dart' show featureId, jsonResponse, catalog;

const _island = GeoFix(LatLng(9.466, 100.046), 12);
const _petersburg = GeoFix(LatLng(59.935, 30.325), 10);
Finder _key(String value) => find.byKey(ValueKey(value));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

class _Flow {
  int calls = 0;
  Future<GeoFix> Function() fix = () async => _island;
  bool empty = false, failed = false;
  double longitude = 100.0462;
  final requests = <http.Request>[];
  Future<void> run(
    WidgetTester tester,
    Future<void> Function() verify, {
    String design = 'glass',
    double width = 390,
    bool enabled = true,
    bool motion = false,
  }) async {
    BuiltInMapCachingProvider.getOrCreateInstance(
      cacheDirectory: '.dart_tool/geo_tiles',
      readOnly: true,
    );
    SharedPreferences.setMockInitialValues({
      'location.cities': jsonEncode(catalog),
      'location.city': 'samui',
      'appearance.design': design,
      'appearance.mapHome': enabled,
      'appearance.mapStyle': 'osm',
      'appearance.animations': motion,
      'appearance.themeMode': design == 'classic' ? 'dark' : 'light',
    });
    await http.runWithClient(
      () async {
        await launch(
          tester,
          loadCities: true,
          precacheFeaturedPhotos: false,
          width: width,
          wrap: (child) => RepositoryProvider<Future<GeoFix> Function()>.value(
            value: () {
              calls++;
              return fix();
            },
            child: child,
          ),
        );
        expect(calls, 0);
        await verify();
        expect(requests.where((request) => request.method != 'GET'), isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
      () => MockClient((request) async {
        requests.add(request);
        switch (request.url.path) {
          case '/v1/cities':
            return jsonResponse(catalog);
          case '/v1/map/features':
            if (failed) return http.Response('', 503);
            return jsonResponse({
              'type': 'FeatureCollection',
              'features': [
                if (!empty && request.url.queryParameters['city'] == 'samui')
                  {
                    'type': 'Feature',
                    'id': featureId,
                    'properties': {
                      'name': 'Дом на острове',
                      'address': 'Пляж, 11',
                      'source': 'fixture',
                    },
                    'geometry': {
                      'type': 'Point',
                      'coordinates': [longitude, 9.466],
                    },
                  },
              ],
            });
          case '/v1/feature/$featureId':
            return jsonResponse({
              'city': 'samui',
              'id': featureId,
              'name': 'Дом на острове',
              'address': 'Пляж, 11',
              'lat': 9.466,
              'lon': longitude,
              'sources': [],
            });
          default:
            return http.Response('', 404);
        }
      }),
    );
  }
}

void main() {
  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design nearby opens the exact building and returns to its result',
      (tester) async {
        final flow = _Flow();
        await flow.run(
          tester,
          () async {
            await _tap(tester, _key('geo-nearby'));
            expect(flow.calls, 1);
            expect(find.byType(MapPositionLayer), findsOneWidget);
            await _tap(tester, find.text('250 м'));
            expect(flow.calls, 1);
            await _tap(tester, _key('nearby-$featureId'));
            final session = tester
                .widget<CitySheetScope>(find.byType(CitySheetScope))
                .coordinator
                .building!;
            expect(session.current!.seed.featureId, featureId);
            expect(_key('geo-panel'), findsNothing);
            await tester.tapAt(const Offset(152, 180));
            await tester.pumpAndSettle();
            expect(_key('nearby-$featureId'), findsOneWidget);
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
            expect(_key('geo-nearby'), findsOneWidget);
          },
          design: design,
          width: 320,
        );
      },
    );
    testWidgets(
      '$design city detection waits for confirmation and keeps the fix',
      (tester) async {
        final flow = _Flow()..fix = () async => _petersburg;
        await flow.run(tester, () async {
          String current() =>
              tester.widget<CityMapPage>(find.byType(CityMapPage)).city.id;
          await _tap(tester, _key('city-selector'));
          expect(flow.calls, 0);
          await _tap(tester, _key('city-detect'));
          expect(current(), 'samui');
          await _tap(tester, find.text('Остаться на Самуи'));
          expect(current(), 'samui');
          await _tap(tester, _key('geo-locate'));
          expect(find.text('Вы в Петербурге?'), findsOneWidget);
          await _tap(tester, find.text('Открыть Санкт-Петербург'));
          expect(current(), 'spb');
          expect(find.byType(MapPositionLayer), findsOneWidget);
          final map = tester
              .widget<FlutterMap>(find.byType(FlutterMap))
              .mapController!;
          expect(map.camera.center.latitude, closeTo(59.935, .002));
          expect(flow.calls, 2);
        }, design: design);
      },
    );
  }
  testWidgets(
    'denial, help, retry and manual search without a new GPS request',
    (tester) async {
      final flow = _Flow()..fix = () async => throw GeoFailure.denied;
      await flow.run(tester, () async {
        await _tap(tester, _key('geo-nearby'));
        await _tap(tester, find.text('Как разрешить доступ'));
        await _tap(tester, find.text('Повторить'));
        await _tap(tester, find.text('Указать точку на карте'));
        await _tap(tester, find.text('Искать в центре карты'));
        expect(find.text('Рядом с точкой'), findsOneWidget);
        expect(flow.calls, 2);
      }, width: 320);
    },
  );
  testWidgets('loading can be dismissed before a late result', (tester) async {
    final pending = Completer<GeoFix>();
    final flow = _Flow()..fix = () => pending.future;
    await flow.run(tester, () async {
      await _tap(tester, _key('geo-locate'));
      await _tap(tester, find.text('Отменить'));
      pending.complete(_petersburg);
      await tester.pumpAndSettle();
      expect(_key('geo-panel'), findsNothing);
      expect(find.byType(MapPositionLayer), findsNothing);
    });
  });
  testWidgets('uncertain fix, outside catalogue and manual city picker', (
    tester,
  ) async {
    final flow = _Flow()..fix = () async => GeoFix(_island.point, 600);
    await flow.run(tester, () async {
      await _tap(tester, _key('geo-nearby'));
      expect(find.text('Примерная позиция'), findsOneWidget);
      flow.fix = () async => const GeoFix(LatLng(0, 0), 10);
      await _tap(tester, find.text('Определить ещё раз'));
      await _tap(tester, find.text('Выбрать город'));
      expect(_key('city-row-spb'), findsOneWidget);
    });
  });
  testWidgets('empty catalogue, wider radius, retryable network error', (
    tester,
  ) async {
    final flow = _Flow()..empty = true;
    await flow.run(tester, () async {
      await _tap(tester, _key('geo-nearby'));
      flow.failed = true;
      await _tap(tester, find.text('Расширить радиус до 2 км'));
      flow.failed = false;
      flow.empty = false;
      await _tap(tester, find.text('Повторить поиск'));
      expect(_key('nearby-$featureId'), findsOneWidget);
      expect(flow.calls, 1);
    });
  });
  testWidgets(
    'a swipe or a tap on the handle cancels without a late camera jump',
    (tester) async {
      final pending = Completer<GeoFix>();
      final flow = _Flow()..fix = () => pending.future;
      await flow.run(tester, () async {
        await tester.tap(_key('geo-locate'));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.fling(_key('geo-handle'), const Offset(0, 120), 1100);
        await tester.pumpAndSettle();
        pending.complete(_island);
        await tester.pumpAndSettle();
        expect(find.byType(MapPositionLayer), findsNothing);
        flow.fix = () async => throw GeoFailure.timeout;
        await _tap(tester, _key('geo-locate'));
        expect(find.text('Не удалось найти вас'), findsOneWidget);
        await _tap(tester, _key('geo-handle'));
        expect(_key('geo-panel'), findsNothing);
      }, motion: true);
    },
  );
  testWidgets(
    'no API: tap an actual map position to search without permission',
    (tester) async {
      final flow = _Flow()..fix = () async => throw GeoFailure.unsupported;
      await flow.run(tester, () async {
        await _tap(tester, _key('geo-nearby'));
        await _tap(tester, find.text('Указать точку на карте'));
        await tester.tapAt(const Offset(165, 330));
        await tester.pumpAndSettle();
        expect(find.text('Рядом с точкой'), findsOneWidget);
        expect(flow.calls, 1);
        await tester.tap(_key('map-home-search-input'));
        await tester.pumpAndSettle();
        expect(_key('geo-panel'), findsNothing);
      });
    },
  );
  test(
    'confirmation rechecks the visible catalogue and the selected city',
    () async {
      SharedPreferences.setMockInitialValues({
        'location.cities': jsonEncode(catalog),
      });
      final cities = await CityCubit.load();
      final geo = MapGeoController(cities, (_) {}, locate: () async => _island);
      await geo.start();
      expect(geo.panel, GeoPanel.confirm);
      geo.confirm();
      expect(geo.open, isFalse);
      expect(geo.fix, isNull);
      await geo.start();
      await cities.choose(cities.cities.last);
      geo.confirm();
      expect(geo.panel, GeoPanel.outside);
      geo.usePoint(const LatLng(0, 0));
      expect(geo.panel, GeoPanel.outside);
      geo.close(forget: true);
      expect(geo.fix, isNull);
      geo.dispose();
      await cities.close();
    },
  );
  testWidgets('nearby moves camera to a building outside the visible map', (
    tester,
  ) async {
    final flow = _Flow()..longitude = 100.054;
    await flow.run(tester, () async {
      await _tap(tester, _key('geo-nearby'));
      await _tap(tester, _key('nearby-$featureId'));
      final map = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!;
      expect(map.camera.center.longitude, closeTo(flow.longitude, .00001));
      expect(_key('map-selected-pin'), findsOneWidget);
    });
  });
  testWidgets('destination names and case match all five city panels', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'location.cities': jsonEncode(world.catalog()),
    });
    final cities = await CityCubit.load();
    addTearDown(cities.close);
    final catalogue = cities.cities;
    expect(catalogue, hasLength(5));
    for (final (index, city) in catalogue.indexed) {
      final current = catalogue[(index + 1) % catalogue.length];
      await cities.choose(current);
      final geo = MapGeoController(
        cities,
        (_) {},
        locate: () async => GeoFix(LatLng(city.lat, city.lon), 10),
      );
      await geo.start();
      expect(geo.panel, GeoPanel.confirm);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MapGeoPanel(
              geo,
              select: (_) {},
              useCenter: () {},
              chooseCity: () {},
            ),
          ),
        ),
      );
      expect(
        find.text('Открыть ${city.id == 'msk' ? 'Москву' : city.name}'),
        findsOneWidget,
      );
      expect(find.text('Вы в этом городе?'), findsNothing);
      geo.dispose();
    }
  });
  testWidgets('landscape keeps map attribution while the panel is open', (
    tester,
  ) async {
    await _Flow().run(tester, () async {
      tester.view.physicalSize = const Size(640, 360);
      await tester.pumpAndSettle();
      await _tap(tester, _key('geo-nearby'));
      expect(find.textContaining('OpenStreetMap'), findsWidgets);
      expect(_key('geo-handle').hitTestable(), findsOneWidget);
    }, width: 640);
  });
  testWidgets('outside tap and system back dismiss location, not the map', (
    tester,
  ) async {
    final flow = _Flow()..fix = () async => throw GeoFailure.unavailable;
    await flow.run(tester, () async {
      await _tap(tester, _key('geo-locate'));
      await tester.tapAt(const Offset(140, 210));
      await tester.pumpAndSettle();
      expect(_key('geo-panel'), findsNothing);
      await _tap(tester, _key('geo-locate'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_key('geo-nearby'), findsOneWidget);
    });
  });
  testWidgets('legacy shell does not offer location', (tester) async {
    await _Flow().run(tester, () async {
      expect(_key('geo-nearby'), findsNothing);
      expect(_key('geo-locate'), findsNothing);
    }, enabled: false);
  });
  test(
    'late results cannot replace a new radius, closed panel or city',
    () async {
      final cities = CityCubit();
      final first = Completer<NearbyResult>();
      const empty = NearbyResult(entries: [], partial: false);
      final geo = MapGeoController(
        cities,
        (_) {},
        locate: () async => _petersburg,
        nearby: (_, _, _, radius, {isCurrent}) =>
            radius == 1000 ? first.future : Future.value(empty),
      );
      await geo.start(search: true);
      expect(geo.panel, GeoPanel.loading);
      await geo.load(1000);
      geo.confirm();
      expect(geo.panel, GeoPanel.loading);
      await geo.load(250);
      first.complete(const NearbyResult(entries: [], partial: true));
      await first.future;
      expect(geo.result, empty);
      geo.syncCity('samui');
      await geo.start();
      expect(geo.fix, isNull);
      expect(geo.result, isNull);
      expect(geo.open, isFalse);
      geo.dispose();
      await cities.close();
    },
  );
}
