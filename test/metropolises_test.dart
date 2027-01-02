import 'building_detail_navigation.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:steriaf/ui/widgets/map_contour_layer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/widgets/metropolis_house_loader.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/city_sheet_shell.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';

import 'launch.dart';
import 'settings_navigation.dart';

const _samui = {
  'id': 'samui',
  'name': 'Самуи',
  'lat': 9.512,
  'lon': 100.005,
  'zoom': 12,
  'bounds': [99.89, 9.4, 100.13, 9.62],
  'footprints': true,
};
const _msk = {
  'id': 'msk',
  'name': 'Москва',
  'lat': 55.75,
  'lon': 37.62,
  'zoom': 13,
  'bounds': [36.80, 55.14, 37.97, 56.02],
  'footprints': true,
  'coverage': 'Москва, административные границы (OSM relation 102269)',
  'coverage_note': 'Снимок OSM: неполные контуры исключены, полнота относительно реального города не подтверждена.',
  'snapshot': '2026-12-29T21:22:51Z',
  'building_count': 100000,
  'research_enabled': false,
  'illustration_enabled': false,
};
const _bkk = {
  'id': 'bangkok',
  'name': 'Бангкок',
  'lat': 13.75,
  'lon': 100.5,
  'zoom': 13,
  'bounds': [100.45, 13.70, 100.55, 13.82],
  'footprints': true,
  'coverage': 'Пять исторических районов у реки Чаупхрая',
  'coverage_note': 'Не весь Бангкок; полнота внутри районов не подтверждена.',
  'snapshot': '2026-12-29T21:22:51Z',
  'building_count': 20803,
  'research_enabled': false,
  'illustration_enabled': false,
};
Map<String, dynamic> catalog({bool metro = true}) => {
  'cities': [
    City.spb.toJson(),
    _samui,
    if (metro) ...[_msk, _bkk],
  ],
};
String id(String city) => '$city-osm-way-42';
String title(String city) =>
    city == 'msk' ? 'Fixture Moscow Building' : 'Fixture Bangkok Building';
double lat(String city) => city == 'msk' ? 55.75 : 13.75;
double lon(String city) => city == 'msk' ? 37.62 : 100.5;
Map<String, dynamic> fact(String value) => {
  'value': value,
  'confidence': 'source_reported',
  'verified': false,
  'evidence': 'source_dataset',
  'source': {
    'url': 'https://how-old-is-this.house/fixture',
    'title': 'Dataset fixture',
    'license': 'ODbL-1.0',
    'match': 'exact_address_geometry',
    'snapshot': '2026-12-29T21:22:51Z',
  },
};
Map<String, dynamic> house(String city) => {
  'city_id': city, 'feature_id': id(city),
  'r_name': title(city),
  'r_adress': 'Fixture address $city',
  'r_years_string': '1920',
  'r_architect': 'Fixture architect', 'r_style': 'Fixture style',
  'lat': lat(city), 'lon': lon(city),
  'purpose': {
    'now': 'Fixture purpose',
    'was': 'Fixture original use',
    'ai': false,
  },
  'research_info': {
    'name': fact(title(city)),
    'address': fact('Fixture address $city'),
    'years': {...fact('1920'), 'precision': 'approximate_or_sentinel'},
    'architect': fact('Fixture architect'),
    'style': fact('Fixture style'),
    'purpose': fact('Fixture purpose'),
    'original_purpose': fact('Fixture original use'),
  },
  // Defensive fixture: newer or malformed backend must not enable paid paths.
  'illustration': '/v1/illustration/unsafe',
  'illustration_beta': '/v1/illustration/unsafe/beta',
  'purpose_url': '/v1/purpose/unsafe',
};
Map<String, dynamic> detail(String city) => {
  'city': city,
  'id': id(city),
  'name': title(city),
  'address': 'Fixture address $city',
  'status': 'partial',
  'lat': lat(city),
  'lon': lon(city),
  'house': house(city),
  'info': {
    ...house(city)['research_info'] as Map,
    'imported_name': fact('Historic alternative name'),
  },
  'sources': [
    {
      'url': 'https://how-old-is-this.house/fixture',
      'title': 'Dataset fixture',
    },
  ],
  'site_scope': 'organization',
  'site_info': {
    'name': fact('Fixture public place'),
    'purpose': fact('Fixture public cafe'),
    'year': fact('1777'), // never show site historical attributes
  },
};
http.Response jsonResponse(Object data, [int status = 200]) =>
    http.Response.bytes(
      utf8.encode(json.encode(data)),
      status,
      headers: {'content-type': 'application/json'},
    );
Map<String, dynamic> polygon(String city) {
  final x = lon(city), y = lat(city);
  return {
    'type': 'FeatureCollection',
    'truncated': false,
    'features': [
      {
        'type': 'Feature',
        'id': id(city),
        'properties': {'name': title(city), 'source': 'osm', 'has_info': true},
        'geometry': {
          'type': 'Polygon',
          'coordinates': [
            [
              [x - .0005, y - .0005],
              [x + .0005, y - .0005],
              [x + .0005, y + .0005],
              [x - .0005, y + .0005],
              [x - .0005, y - .0005],
            ],
          ],
        },
      },
    ],
  };
}

http.Response response(http.Request r, {bool metro = true}) {
  final p = r.url.path, city = r.url.queryParameters['city'];
  if (p == '/v1/cities') return jsonResponse(catalog(metro: metro));
  if (p == '/v1/city/houses' && ['msk', 'bangkok'].contains(city)) {
    return jsonResponse({
      'houses': [house(city!)],
      'total': 1,
    });
  }
  if (p == '/v1/city/houses') return jsonResponse({'houses': [], 'total': 0});
  if (city == 'msk' || city == 'bangkok') {
    if (p == '/v1/feature/${id(city!)}') return jsonResponse(detail(city));
    if (p == '/v1/map/features') return jsonResponse(polygon(city));
    if (p == '/v1/house') return jsonResponse(house(city));
    if (p == '/v1/suggest')
      return jsonResponse({
        'suggestions': [
          {
            'type': 'house',
            'title': title(city),
            'subtitle': 'Fixture address $city',
            'query': title(city),
            'city_id': city,
            'feature_id': id(city),
          },
        ],
      });
  }
  return http.Response('', 404);
}

Future<void> choose(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(const ValueKey('city-selector')));
  await tester.pumpAndSettle();
  final target = find.text(name).last;
  // Long catalogues at 320px may require the full detent. Exercise the
  // actual sheet interaction instead of tapping an off-screen row.
  if (target.hitTestable().evaluate().isEmpty) {
    final handle = find.byKey(const ValueKey('steria-sheet-detent'));
    if (handle.evaluate().isNotEmpty) {
      await tester.tap(handle);
      await tester.pumpAndSettle();
    }
    if (target.evaluate().isNotEmpty) await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  test('Catalog advertises metropolises dynamically; independent rollback remembers last core and selected city', () async {
    SharedPreferences.setMockInitialValues({});
    bool active = true;
    await http.runWithClient(() async {
      final cubit = await CityCubit.load();
      expect(cubit.cities.map((c) => c.id), ['spb']);
      await cubit.refresh();
      expect(cubit.cities.map((c) => c.id), ['spb', 'samui', 'msk', 'bangkok']);
      await cubit.choose(cubit.cities.singleWhere((c) => c.id == 'samui'));
      await cubit.choose(cubit.cities.singleWhere((c) => c.id == 'bangkok'));
      await cubit.setMetropolises(false);
      expect(cubit.cities.map((c) => c.id), ['spb', 'samui']);
      expect(cubit.state.id, 'samui');
      expect(cubit.enabled, isTrue);
      await cubit.setMetropolises(true);
      expect(cubit.state.id, 'bangkok');
      final restored = await CityCubit.load();
      expect(restored.state.id, 'bangkok');
      active = false;
      await restored.refresh();
      expect(restored.cities.map((c) => c.id), ['spb', 'samui']);
      expect(restored.state.id, 'samui');
      await restored.setEnabled(false);
      expect(restored.state.id, 'spb');
      await restored.setEnabled(true);
      expect(restored.state.id, 'samui');
      await cubit.close();
      await restored.close();
    }, () => MockClient((r) async => response(r, metro: active)));
  });

  test('404 clears stale metro catalogue; older remembered Samui is restored after new-city toggle', () async {
    SharedPreferences.setMockInitialValues({
      'location.city': 'samui',
      'location.cities': json.encode(catalog()),
    });
    bool absent = false;
    await http.runWithClient(
      () async {
        final cubit = await CityCubit.load();
        expect(cubit.state.id, 'samui');
        await cubit.choose(cubit.cities.singleWhere((c) => c.id == 'msk'));
        await cubit.setMetropolises(false);
        expect(cubit.state.id, 'samui');
        await cubit.setMetropolises(true);
        expect(cubit.state.id, 'msk');
        absent = true;
        await cubit.refresh();
        expect(cubit.cities.map((c) => c.id), ['spb']);
        expect(cubit.state.id, 'spb');
        expect(cubit.showControls, isFalse);
        await cubit.close();
      },
      () => MockClient(
        (r) async => absent ? http.Response('', 404) : response(r),
      ),
    );
  });

  test(
    'Source-reported facts are not AI-found, new cities reject paid endpoints',
    () async {
      final data = HouseData.fromJson(house('msk'), cityId: 'msk');
      expect(data.hasAiFound, isFalse);
      expect(data.hasSourceReported, isTrue);
      expect(data.fact('years')!.sourceReported, isTrue);
      expect(data.fact('years')!.sourceLicense, 'ODbL-1.0');
      expect(data.fact('years')!.sourceMatch, 'exact_address_geometry');
      expect(data.illustration, isNull);
      expect(data.illustrationBeta, isNull);
      expect(data.purposeUrl, isNull);
      int requests = 0;
      await http.runWithClient(
        () async {
          await expectLater(
            CityFeatureRepository().detail('msk', id('msk'), session: 'owner'),
            throwsA(isA<FeatureRequestFailure>()),
          );
          expect(requests, 0);
          final found = await HouseRepository().search(
            'Fixture Moscow Building',
            city: 'msk',
          );
          expect(found.cityId, 'msk');
          expect(found.featureId, id('msk'));
          expect(requests, 1);
        },
        () => MockClient((r) async {
          requests++;
          expect(r.method, 'GET');
          return response(r);
        }),
      );
    },
  );

  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design: new city home, search, details and rollback without paid requests',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'appearance.themeMode': 'dark',
          'account.session': 'owner',
          'location.cities': json.encode(catalog()),
          'location.city': 'spb',
        });
        final calls = <http.Request>[];
        await http.runWithClient(
          () async {
            await launch(tester, width: 390, loadCities: true);
            expect(find.text('Здания Петербурга'), findsOneWidget);
            await choose(tester, 'Москва');
            expect(find.text('Здания Москвы'), findsOneWidget);
            expect(find.text(title('msk')), findsOneWidget);
            expect(find.text('Здания Петербурга'), findsNothing);
            await tester.tap(find.text(title('msk')));
            await tester.pumpAndSettle();
            expect(find.byType(MetropolisHouseLoader), findsOneWidget);
            Future<void> reveal(String text) => revealBuildingFact(tester, find.text(text));

            await reveal('Fixture original use');
            expect(find.text('Fixture original use'), findsOneWidget);
            await reveal('1920');
            expect(find.text('1920'), findsWidgets);
            await reveal('Дата приблизительная или условная по источнику');
            expect(
              find.text('Дата приблизительная или условная по источнику'),
              findsOneWidget,
            );
            expect(find.text('Сопоставление: адрес и контур'), findsWidgets);
            expect(find.text(sourceReportedLabel), findsWidgets);
            expect(find.text(aiFoundLabel), findsNothing);
            await openBuildingSupplement(tester);
            await reveal('Fixture public cafe');
            expect(find.text('Fixture public cafe'), findsOneWidget);
            expect(find.text('Historic alternative name'), findsNothing);
            await reveal('Об источниках и данных');
            await tester.tap(find.text('Об источниках и данных'));
            await tester.pumpAndSettle();
            await reveal('Historic alternative name');
            expect(find.text('Historic alternative name'), findsOneWidget);
            expect(find.text('1777'), findsNothing);
            expect(find.text('Найти сведения'), findsNothing);
            expect(find.byType(ResearchDesk), findsNothing);
            expect(find.text('ИИ Бета'), findsNothing);
            await closeBuildingSupplement(tester);
            Navigator.of(tester.element(find.byType(MetropolisHouseLoader)))
                .pop();
            await tester.pumpAndSettle();
            await choose(tester, 'Бангкок');
            expect(find.text('Здания Бангкока'), findsOneWidget);
            expect(find.text(title('msk')), findsNothing);
            expect(
              find.textContaining('Пять исторических районов'),
              findsNothing,
            );
            expect(find.textContaining('20803'), findsNothing);
            final additional = find.text('Дополнительная информация');
            await tester.tap(additional);
            await tester.pumpAndSettle();
            expect(
              find.textContaining('Пять исторических районов'),
              findsOneWidget,
            );
            expect(find.textContaining('20803'), findsOneWidget);
            await tester.tap(additional);
            await tester.pumpAndSettle();
            expect(find.textContaining('20803'), findsNothing);
            final field = find.byType(EditableText);
            await tester.tap(field);
            await tester.enterText(field, 'Fixture Bangkok');
            await tester.pump(const Duration(milliseconds: 300));
            await tester.pumpAndSettle();
            final row = find.byKey(ValueKey('suggestion-${id('bangkok')}'));
            expect(row, findsOneWidget);
            await tester.tap(row);
            await tester.pumpAndSettle();
            expect(find.byType(MetropolisHouseLoader), findsOneWidget);
            expect(find.text(title('bangkok')), findsWidgets);
            const coverage =
                'Не весь Бангкок; полнота внутри районов не подтверждена.';
            expect(find.text(coverage), findsNothing);
            await openBuildingSupplement(tester);
            await reveal('Об источниках и данных');
            await tester.tap(find.text('Об источниках и данных'));
            await tester.pumpAndSettle();
            expect(find.text(coverage), findsOneWidget);
            expect(
              find.text(
                'Пять исторических районов у реки, не весь Бангкок. Полнота базы не подтверждена.',
              ),
              findsOneWidget,
            );
            await closeBuildingSupplement(tester);
            Navigator.of(tester.element(find.byType(MetropolisHouseLoader)))
                .pop();
            await tester.pumpAndSettle();
            await tester.tap(find.text('Настройки').last);
            await tester.pumpAndSettle();
            await openCompactSettingsSection(tester, 'map');
            final toggle = find.byKey(const ValueKey('metropolises-switch'));
            await tester.scrollUntilVisible(
              toggle,
              200,
              scrollable: find.byType(Scrollable).last,
            );
            await tester.ensureVisible(toggle);
            await tester.pumpAndSettle();
            await tester.tap(toggle);
            await tester.pumpAndSettle();
            final cubit = tester.element(toggle).read<CityCubit>();
            expect(cubit.metropolises, isFalse);
            expect(cubit.state.id, 'spb');
            expect(cubit.cities.map((c) => c.id), ['spb', 'samui']);
            await returnToSettingsRoot(tester);
            await tester.tap(find.text('Поиск').last);
            await tester.pumpAndSettle();
            expect(find.text('Здания Петербурга'), findsOneWidget);
            expect(calls.where((r) => r.method == 'POST'), isEmpty);
            expect(
              calls.where(
                (r) =>
                    r.url.path.startsWith('/v1/illustration/') ||
                    r.url.path.startsWith('/v1/purpose/') ||
                    r.url.path == '/v1/research/quota',
              ),
              isEmpty,
            );
          },
          () => MockClient((r) async {
            calls.add(r);
            return response(r);
          }),
        );
      },
    );
  }

  testWidgets(
    'Moscow map keeps loaded outlines during an outage and retries the current viewport',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.animations': false,
        'location.city': 'msk',
        'location.cities': json.encode(catalog()),
      });
      final viewports = <http.Request>[];
      var offline = false, moved = false;
      const closeUpId = 'msk-osm-way-43';
      final closeUp = polygon('msk');
      closeUp['features'].single['id'] = closeUpId;
      await http.runWithClient(
        () async {
          await launch(tester, width: 390, loadCities: true);
          await tester.tap(find.text('Карта').last);
          final layer = find.byType(MapContourLayer);
          String? outline() => tester
              .widget<MapContourLayer>(layer)
              .polygons
              .single
              .hitValue;
          Future<void> settleViewport() async {
            await tester.pumpAndSettle();
            await tester.pump(const Duration(milliseconds: 400));
            await tester.pumpAndSettle();
          }

          /// The requested squares cover the whole screen.
          void expectCovered(Iterable<http.Request> requests) {
            final boxes = [
              for (final r in requests)
                r.url.queryParameters['bbox']!.split(',').map(double.parse).toList(),
            ];
            expect(requests.every((r) => r.method == 'GET' &&
                r.url.queryParameters['city'] == 'msk'), isTrue);
            final bounds = MapCamera.of(tester.element(layer)).visibleBounds;
            for (final point in [bounds.northWest, bounds.northEast, bounds.southWest, bounds.southEast, bounds.center]) {
              expect(boxes.any((it) =>
                it[0] - .00001 <= point.longitude && it[2] + .00001 >= point.longitude &&
                it[1] - .00001 <= point.latitude && it[3] + .00001 >= point.latitude), isTrue);
            }
          }

          await settleViewport();
          final provider = tester
              .widget<TileLayer>(find.byType(TileLayer))
              .tileProvider;
          expectCovered(viewports);
          expect(viewports.map((r) => r.url).toSet(), hasLength(viewports.length));
          final first = viewports.length;
          expect(outline(), id('msk'));

          // A closer look needs nothing new, also without a connection.
          offline = true;
          await tester.tap(find.byKey(const ValueKey('map-zoom-in')));
          await settleViewport();
          expect(viewports, hasLength(first));
          expect(find.text('Повторить'), findsNothing);

          final controller = tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
          final home = controller.camera.center;
          controller.move(LatLng(home.latitude, home.longitude + .06), 17);
          await settleViewport();
          expect(viewports.length, greaterThan(first));
          expect(
            find.text(
              'Не удалось загрузить объекты. Последние данные сохранены.',
            ),
            findsOneWidget,
          );
          expect(outline(), id('msk'));

          offline = false;
          moved = true;
          final failed = viewports.length;
          await tester.tap(find.text('Повторить'));
          await settleViewport();
          expectCovered(viewports.skip(failed));
          expect(find.text('Повторить'), findsNothing);
          expect(outline(), closeUpId);
          expect(
            tester.widget<TileLayer>(find.byType(TileLayer)).tileProvider,
            same(provider),
          );

          final all = viewports.length;
          controller.move(home, 16);
          await settleViewport();
          expect(viewports, hasLength(all), reason: 'the squares are kept');
          expect(outline(), id('msk'));
        },
        () => MockClient((request) async {
          if (request.url.path == '/v1/map/features') {
            viewports.add(request);
            if (offline) return http.Response('', 503);
            if (moved)
              return jsonResponse(closeUp);
          }
          return response(request);
        }),
      );
    },
  );

  const annex = 'msk-osm-way-43';
  for (final (scenario, offset, annexOnTop, expected) in [
    ('leaves the empty courtyard unselected', 0.0, false, null),
    ('opens the annex visible through the courtyard', .0004, false, annex),
    ('opens the smaller overlapping outline painted last', .001, true, annex),
    ('opens the smaller overlapping outline painted first', .001, false, annex),
  ]) {
    testWidgets('Moscow map $scenario', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.animations': false,
        'location.city': 'msk',
        'location.cities': json.encode(catalog()),
      });
      final x = lon('msk'), y = lat('msk');
      List<List<double>> ring(double west, double east, double halfHeight) => [
        [x + west, y - halfHeight],
        [x + east, y - halfHeight],
        [x + east, y + halfHeight],
        [x + west, y + halfHeight],
        [x + west, y - halfHeight],
      ];
      Map<String, dynamic> building(
        String featureId,
        List<List<List<double>>> rings,
      ) => {
        'type': 'Feature',
        'id': featureId,
        'properties': {'name': featureId, 'source': 'osm', 'has_info': true},
        'geometry': {'type': 'Polygon', 'coordinates': rings},
      };
      final small = building(annex, [ring(.0002, .0015, .00045)]);
      final large = building(id('msk'), [
        ring(-.0025, .0025, .0013),
        ring(-.0006, .0006, .0003).reversed.toList(),
      ]);
      final features = {
        'type': 'FeatureCollection',
        'features': annexOnTop ? [large, small] : [small, large],
      };
      final detailRequests = <http.Request>[];
      final mapCalls = <http.Request>[];
      await http.runWithClient(
        () async {
          await launch(tester, width: 390, loadCities: true);
          await tester.tap(find.text('Карта').last);
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pumpAndSettle();
          final layer = find.byType(MapContourLayer);
          expect(
            tester.widget<MapContourLayer>(layer).polygons,
            hasLength(2),
          );
          final camera = MapCamera.of(tester.element(layer));
          final local = camera.latLngToScreenOffset(LatLng(y, x + offset));
          await tester.tapAt(
            tester.getTopLeft(find.byType(FlutterMap)) + local,
          );
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pumpAndSettle();
          final more = find.byKey(const ValueKey('map-preview-details'));
          expect(mapCalls.where((r)=>r.method=='POST'||r.url.path.startsWith('/v1/photo/')||r.url.path.startsWith('/v1/illustration/')),isEmpty);
          expect(find.byType(HousePicture),findsNothing);
          expect(find.byType(MetropolisHouseLoader), findsNothing);
          if (expected == null) {
            expect(detailRequests,isEmpty);
            expect(more, findsNothing);
          } else {
            expect(tester.widget<Text>(find.byKey(const ValueKey('map-building-title'))).data,expected);
            expect(more, findsOneWidget);
            final session=CitySheetScope.maybeOf(tester.element(find.byType(CityMapPage)))!.coordinator.building!;
            expect(session.current!.settled.value,isFalse);
            final request = detailRequests.single;
            expect(request.method, 'GET');
            expect(request.url.path, '/v1/feature/$expected');
            expect(request.url.queryParameters['city'], 'msk');
            await tester.tap(more);
            await tester.pumpAndSettle();
            expect(detailRequests,hasLength(1));
            expect(session.current!.settled.value,isTrue);
            expect(find.byType(CityMapPage),findsOneWidget);
            expect(mapCalls.where((r)=>r.method=='POST'),isEmpty);
            expect(find.byType(MetropolisHouseLoader), findsOneWidget);
            expect(find.text(expected), findsWidgets);
          }
        },
        () => MockClient((request) async {
          mapCalls.add(request);
          if (request.url.path == '/v1/map/features')
            return jsonResponse(features);
          if (request.url.path.startsWith('/v1/feature/')) {
            final featureId = request.url.pathSegments.last;
            detailRequests.add(request);
            return jsonResponse({
              'city': 'msk',
              'id': featureId,
              'name': featureId,
              'status': 'metadata_only',
            });
          }
          return response(request);
        }),
      );
    });
  }

  testWidgets(
    'Bangkok map opens polygon into data-only card with explicit coverage',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.animations': false,
        'location.city': 'bangkok',
        'location.cities': json.encode(catalog()),
        'account.session': 'owner',
      });
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await launch(tester, width: 390, loadCities: true);
          await tester.tap(find.text('Карта').last);
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pumpAndSettle();
          expect(find.byType(FlutterMap), findsOneWidget);
          expect(
            find.byKey(const ValueKey('map-city-coverage')),
            findsOneWidget,
          );
          expect(
            tester
                .widget<MapContourLayer>(find.byType(MapContourLayer))
                .polygons,
            isNotEmpty,
          );
          await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
          await tester.pump(const Duration(milliseconds:150));
          await tester.pumpAndSettle();
          final session=CitySheetScope.maybeOf(tester.element(find.byType(CityMapPage)))!.coordinator.building!;
          Iterable<http.Request> details()=>calls.where((r)=>r.url.path=='/v1/feature/${id('bangkok')}');
          expect(details(),hasLength(1));
          expect(details().single.method,'GET');
          expect(details().single.url.queryParameters['city'],'bangkok');
          expect(session.current!.settled.value,isFalse);
          expect(find.byType(MetropolisHouseLoader),findsNothing);
          expect(find.byType(HousePicture),findsNothing);
          expect(calls.where((r)=>r.method=='POST'||r.url.path.startsWith('/v1/photo/')||r.url.path.startsWith('/v1/illustration/')),isEmpty);
          final more=find.byKey(const ValueKey('map-preview-details'));
          if(more.hitTestable().evaluate().isNotEmpty){
            await tester.tap(more);
          }else{
            // Rich medium rows may extend beyond the viewport: the same
            // root sheet expands through its handle without another GET.
            await tester.tap(find.byKey(const ValueKey('steria-sheet-detent')));
          }
          await tester.pumpAndSettle();
          expect(session.current!.settled.value,isTrue);
          expect(details(),hasLength(1));
          expect(find.byType(CityMapPage),findsOneWidget);
          expect(find.byType(MetropolisHouseLoader), findsOneWidget);
          expect(find.text(title('bangkok')), findsWidgets);
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
          expect(
            calls.where(
              (r) =>
                  r.url.path == '/v1/map/features' &&
                  r.url.queryParameters['city'] == 'bangkok',
            ),
            isNotEmpty,
          );
        },
        () => MockClient((r) async {
          calls.add(r);
          return response(r);
        }),
      );
    },
  );
  testWidgets(
    'Empty/offline metro catalogue is honest and isolated from Samui examples',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.animations': false,
        'location.city': 'msk',
        'location.cities': json.encode(catalog()),
      });
      bool offline = true;
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await launch(tester, width: 390, loadCities: true);
          expect(
            find.text('Не удалось загрузить базу города. Попробуйте позже.'),
            findsOneWidget,
          );
          expect(find.text('Примеры объектов на карте'), findsNothing);
          expect(find.text(title('msk')), findsNothing);
          offline = false;
          await tester.tap(find.text('Повторить'));
          await tester.pumpAndSettle();
          expect(
            find.textContaining('В каталоге пока нет опубликованных карточек'),
            findsOneWidget,
          );
          expect(find.text('Примеры объектов на карте'), findsNothing);
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == '/v1/city/houses' &&
              r.url.queryParameters['city'] == 'msk')
            return offline
                ? http.Response('', 500)
                : jsonResponse({'houses': [], 'total': 0});
          return response(r);
        }),
      );
    },
  );

  testWidgets('Delayed Moscow feed is discarded after switching to Bangkok', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'appearance.animations': false,
      'location.city': 'spb',
      'location.cities': json.encode(catalog()),
    });
    final delayed = Completer<http.Response>();
    await http.runWithClient(
      () async {
        await launch(tester, width: 390, loadCities: true);
        final cubit = tester
            .element(find.byKey(const ValueKey('city-selector')))
            .read<CityCubit>();
        await cubit.choose(cubit.cities.singleWhere((c) => c.id == 'msk'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const ValueKey('city-extra-msk')), findsOneWidget);
        await cubit.choose(cubit.cities.singleWhere((c) => c.id == 'bangkok'));
        await tester.pumpAndSettle();
        expect(find.text(title('bangkok')), findsOneWidget);
        delayed.complete(
          jsonResponse({
            'houses': [house('msk')],
            'total': 1,
          }),
        );
        await tester.pumpAndSettle();
        expect(find.text(title('msk')), findsNothing);
        expect(find.text(title('bangkok')), findsOneWidget);
      },
      () => MockClient((r) async {
        if (r.url.path == '/v1/city/houses' &&
            r.url.queryParameters['city'] == 'msk')
          return delayed.future;
        return response(r);
      }),
    );
  });
  testWidgets(
    'Bangkok public POI alias search opens the contour and keeps site scope separate',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.animations': false,
        'location.city': 'bangkok',
        'location.hidden_treasures_beta': false,
        'location.cities': json.encode(catalog()),
        'account.session': 'owner',
      });
      final requests = <http.Request>[];
      final identity = {
        'decision': 'accepted',
        'scope': 'site',
        'name': 'Fixture public place',
        'purpose': 'amenity:cafe',
        'source_id': 'node/42',
        'source_url': 'https://www.openstreetmap.org/node/42',
        'snapshot': '2026-12-26T00:00:00Z',
        'provenance': 'osm',
        'reason': 'unique_public_poi_inside',
      };
      await http.runWithClient(
        () async {
          await launch(tester, width: 390, loadCities: true);
          final field = find.byType(EditableText);
          await tester.tap(field);
          await tester.enterText(field, 'Fixture public');
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pumpAndSettle();
          final row = find.byKey(ValueKey('suggestion-${id('bangkok')}'));
          expect(row, findsOneWidget);
          expect(find.text('OpenStreetMap · объект в здании'), findsOneWidget);
          await tester.tap(row);
          await tester.pumpAndSettle();
          expect(find.byType(MetropolisHouseLoader), findsOneWidget);
          expect(find.text(title('bangkok')), findsWidgets);
          await openBuildingSupplement(tester);
          await revealBuildingFact(tester, find.text('Fixture public place'));
          expect(find.text('Fixture public place'), findsOneWidget);
          expect(find.text('Fixture public cafe'), findsOneWidget);
          expect(find.text('1777'), findsNothing);
          expect(
            requests.where(
              (r) =>
                  r.url.path == '/v1/osm/search' &&
                  r.url.queryParameters['city'] == 'bangkok',
            ),
            hasLength(1),
          );
          expect(requests.where((r) => r.method == 'POST'), isEmpty);
          expect(
            requests.where((r) => r.url.path == '/v1/research/quota'),
            isEmpty,
          );
        },
        () => MockClient((r) async {
          requests.add(r);
          if (r.url.path == '/v1/osm/search') {
            expect(r.url.queryParameters['city'], 'bangkok');
            return jsonResponse({
              'enabled': true,
              'results': [
                {
                  'feature_id': id('bangkok'),
                  'identity': identity,
                  'lat': 13.75,
                  'lon': 100.5,
                },
              ],
            });
          }
          return response(r);
        }),
      );
    },
  );
}
