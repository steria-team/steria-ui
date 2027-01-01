import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:steriaf/ui/widgets/map_contour_layer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'settings_navigation.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/bloc/suggest/suggest.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';

import 'launch.dart';

const _samui = {
  'id': 'samui',
  'name': 'Самуи',
  'lat': 9.55,
  'lon': 100.06,
  'zoom': 17,
  'bounds': [99.9, 9.4, 100.2, 9.7],
  'footprints': true,
};
final _catalog = {
  'cities': [City.spb.toJson(), _samui],
};
http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(json.encode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

// Actual read-only production responses observed 2026-12-30.
// Source: OpenStreetMap contributors (ODbL).
const _liveSamui = {
  'id': 'samui',
  'name': 'Самуи',
  'lat': 9.512,
  'lon': 100.005,
  'zoom': 12,
  'bounds': [99.89, 9.4, 100.13, 9.62],
  'footprints': true,
};
const _namedId = 'samui-osm-way-1144600396';
const _unnamedId = 'samui-osm-way-1144599352';
const _named = {
  'id': _namedId,
  'city': 'samui',
  'status': 'metadata_only',
  'name': 'Bonny hotel',
  'lat': 9.46582285,
  'lon': 100.0453893,
  'sources': [
    {
      'url': 'https://www.openstreetmap.org/way/1144600396',
      'title': 'OpenStreetMap',
    },
  ],
};
const _unnamed = {
  'id': _unnamedId,
  'city': 'samui',
  'status': 'metadata_only',
  'lat': 9.4627598,
  'lon': 100.04470345,
  'sources': [
    {
      'url': 'https://www.openstreetmap.org/way/1144599352',
      'title': 'OpenStreetMap',
    },
  ],
  'reason': 'unidentified_building',
};
const _realMap = {
  'type': 'FeatureCollection',
  'truncated': false,
  'features': [
    {
      'type': 'Feature',
      'id': _namedId,
      'geometry': {
        'type': 'Polygon',
        'coordinates': [
          [
            [100.0452735, 9.4658553],
            [100.0454521, 9.4657216],
            [100.0455051, 9.4657904],
            [100.0453264, 9.4659241],
            [100.0452735, 9.4658553],
          ],
        ],
      },
      'properties': {
        'name': 'Bonny hotel',
        'source': 'OpenStreetMap',
        'has_info': false,
        'source_url': 'https://www.openstreetmap.org/way/1144600396',
      },
    },
    {
      'type': 'Feature',
      'id': _unnamedId,
      'geometry': {
        'type': 'Polygon',
        'coordinates': [
          [
            [100.0445283, 9.4628686],
            [100.044599, 9.4628309],
            [100.0445641, 9.462767],
            [100.0446281, 9.4627329],
            [100.0446115, 9.4627026],
            [100.0448003, 9.4626021],
            [100.0448786, 9.4627452],
            [100.0445551, 9.4629175],
            [100.0445283, 9.4628686],
          ],
        ],
      },
      'properties': {
        'source': 'OpenStreetMap',
        'has_info': false,
        'source_url': 'https://www.openstreetmap.org/way/1144599352',
      },
    },
  ],
};
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'Petersburg map retries a failed read, polls and opens the verified house',
    (tester) async {
      SharedPreferences.setMockInitialValues({'account.session': 'fixture'});
      final account = await AccountCubit.load();
      final cities = await CityCubit.load();
      addTearDown(account.close);
      addTearDown(cities.close);
      const id = 'spb-map-1';
      const feature = CityFeature(
        id: id,
        name: 'Дом на карте',
        address: 'Невский, 28',
        source: 'OpenStreetMap',
        hasInfo: false,
        rings: [],
      );
      final calls = <String>[];
      HouseData? opened;
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            MultiBlocProvider(
              providers: [
                BlocProvider.value(value: account),
                BlocProvider.value(value: cities),
              ],
              child: MaterialApp(
                home: Builder(
                  builder: (context) => Scaffold(
                    body: TextButton(
                      child: const Text('Открыть объект'),
                      onPressed: () => openCityFeature(
                        context,
                        City.spb,
                        feature,
                        (house) => opened = house,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Открыть объект'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Не удалось загрузить. Повторить'));
          await tester.pumpAndSettle();
          expect(find.text('Дополнительных сведений пока нет'), findsOneWidget);
          expect(calls, ['GET', 'GET']);
          await tester.tap(find.text('Найти сведения'));
          await tester.pumpAndSettle();
          expect(find.text('Ищем сведения…'), findsOneWidget);
          await tester.pump(const Duration(seconds: 3));
          await tester.pumpAndSettle();
          expect(find.text('Год постройки'), findsOneWidget);
          expect(find.text('1904'), findsOneWidget);
          await tester.tap(find.text('Подробнее'));
          await tester.pumpAndSettle();
          expect(opened?.name, 'Дом Зингера');
          expect(find.text('Открыть объект'), findsOneWidget);
          expect(calls, ['GET', 'GET', 'POST', 'GET']);
        },
        () => MockClient((request) async {
          calls.add(request.method);
          if (calls.length == 1) return http.Response('', 503);
          final starting = request.method == 'POST';
          expect(
            request.url.path,
            starting ? '/v1/feature/$id/research' : '/v1/feature/$id',
          );
          if (starting)
            expect(request.headers['Authorization'], 'Bearer fixture');
          final ready = calls.length == 4;
          return _json({
            'id': id,
            'city': 'spb',
            'name': feature.name,
            'address': feature.address,
            'status': ready
                ? 'known'
                : starting
                ? 'researching'
                : 'metadata_only',
            'lat': 59.93586,
            'lon': 30.32587,
            if (ready) ...{
              'house': {'r_name': 'Дом Зингера', 'r_adress': feature.address},
              'info': {
                'years': {
                  'value': '1904',
                  'checked_at': '2026-12-30',
                  'source': {
                    'url': 'https://example.org/building',
                    'title': 'Архив',
                  },
                },
              },
              'sources': [
                {'url': 'https://example.org/catalog', 'title': 'Каталог'},
              ],
            },
          }, starting ? 202 : 200);
        }),
      );
    },
  );

  test('City selection persists and disabling restores old Petersburg without losing selection', () async {
    await http.runWithClient(() async {
      final cubit = await CityCubit.load();
      expect(cubit.state.id, 'spb');
      expect(cubit.showControls, false);
      await cubit.refresh();
      expect(cubit.showControls, true);
      await cubit.choose(cubit.cities.last);
      expect(cubit.state.id, 'samui');
      final again = await CityCubit.load();
      expect(again.state.id, 'samui');
      await again.setEnabled(false);
      expect(again.state.id, 'spb');
      expect(again.showControls, false);
      final reloaded = await CityCubit.load();
      expect(reloaded.enabled, false);
      expect(reloaded.state.id, 'spb');
      await reloaded.setEnabled(true);
      expect(reloaded.state.id, 'samui');
      expect(reloaded.showControls, true);
      await cubit.close();
      await again.close();
      await reloaded.close();
    }, () => MockClient((_) async => _json(_catalog)));
  });

  test('Old server has no map or city switch and defaults to spb', () async {
    await http.runWithClient(() async {
      final cubit = await CityCubit.load();
      await cubit.refresh();
      expect(cubit.cities.map((it) => it.id), ['spb']);
      expect(cubit.showControls, false);
      await cubit.close();
    }, () => MockClient((_) async => http.Response('', 404)));
  });

  for (final design in ['glass', 'classic']) {
    testWidgets('$design: choose city and hide SPb featured list', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'appearance.design': design});
      await http.runWithClient(
        () async {
          await launch(tester, width: 600, loadCities: true);
          expect(find.byKey(const ValueKey('city-selector')), findsOneWidget);
          expect(find.text('Здания Петербурга'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('city-selector')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Самуи').last);
          await tester.pumpAndSettle();
          expect(find.text('Здания Петербурга'), findsNothing);
          expect(find.text('Самуи'), findsOneWidget);
          expect(
            find.text('Выберите объект на карте или воспользуйтесь поиском.'),
            findsOneWidget,
          );
          await tester.tap(find.text('Настройки').last);
          await tester.pumpAndSettle();
          await openCompactSettingsSection(tester, 'map');
          final toggle = find.text('Новый режим городов и карты');
          await tester.scrollUntilVisible(
            toggle,
            120,
            scrollable: find.byType(Scrollable).hitTestable().first,
          );
          if (toggle.hitTestable().evaluate().isEmpty) {
            await tester.scrollUntilVisible(toggle.hitTestable(),120,scrollable:find.byType(Scrollable).hitTestable().first);
          }
          expect(toggle.hitTestable(), findsOneWidget);
          final cities = tester.element(toggle.hitTestable()).read<CityCubit>();
          await tester.tap(toggle.hitTestable());
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(cities.enabled, false);
          await returnToSettingsRoot(tester);
          await tester.tap(find.text('Поиск').last);
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('city-selector')), findsNothing);
          expect(find.text('Здания Петербурга'), findsOneWidget);
          await tester.tap(find.text('Настройки').last);
          await tester.pumpAndSettle();
          await openCompactSettingsSection(tester, 'map');
          // Settings can contain an independent loading indicator while the
          // saved scroll position is restored. Wait for the transition, then
          // assert the actual switch is visible and operable.
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.scrollUntilVisible(
            toggle,
            120,
            scrollable: find.byType(Scrollable).hitTestable().first,
          );
          if (toggle.hitTestable().evaluate().isEmpty) {
            await tester.scrollUntilVisible(toggle.hitTestable(),120,scrollable:find.byType(Scrollable).hitTestable().first);
          }
          expect(toggle.hitTestable(), findsOneWidget);
          final citiesAgain = tester.element(toggle.hitTestable()).read<CityCubit>();
          await tester.tap(toggle.hitTestable());
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(citiesAgain.enabled, true);
          await returnToSettingsRoot(tester);
          await tester.tap(find.text('Поиск').last);
          await tester.pumpAndSettle();
          expect(find.text('Самуи'), findsOneWidget);
          expect(find.text('Здания Петербурга'), findsNothing);
        },
        () => MockClient(
          (request) async => request.url.path == '/v1/cities'
              ? _json(_catalog)
              : http.Response('', 404),
        ),
      );
    });
  }

  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design: Samui named lookup opens only the selected feature and rollback avoids city endpoints',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          if (design == 'glass') 'appearance.themeMode': 'dark',
          'location.cities': json.encode(_catalog),
          'location.city': 'samui',
        });
        final requests = <http.Request>[];
        const fixtures = {
          'Bonny hotel': ('samui-osm-way-1144600396', 'Bonny hotel', ''),
          'J&Ariya Hotel — 26/2, Bang Rak Beach': (
            'samui-osm-way-1270650498',
            'J&Ariya Hotel',
            '26/2, Bang Rak Beach',
          ),
        };
        await http.runWithClient(
          () async {
            await launch(tester, width: 600, loadCities: true);
            for (final entry in fixtures.entries) {
              final field = find.byType(EditableText);
              await tester.enterText(field, entry.key);
              await tester.pump(SuggestCubit.pause);
              await tester.pumpAndSettle();
              await tester.testTextInput.receiveAction(TextInputAction.search);
              await tester.pumpAndSettle();
              await tester.scrollUntilVisible(
                find.text('Дополнить карточку'),
                180,
                scrollable: find.byType(Scrollable).last,
              );
              expect(
                find.text('Дополнить карточку'),
                findsOneWidget,
              );
              expect(
                requests
                    .where((r) => r.url.path == '/v1/feature/${entry.value.$1}')
                    .length,
                1,
              );
              Navigator.of(
                tester.element(find.text('Дополнить карточку')),
              ).pop();
              await tester.pumpAndSettle();
            }
            expect(requests.where((r) => r.method == 'POST'), isEmpty);
            final cityCubit = tester
                .element(find.byType(EditableText))
                .read<CityCubit>();
            await cityCubit.setEnabled(false);
            await tester.pumpAndSettle();
            requests.clear();
            await cityCubit.refresh();
            await tester.enterText(find.byType(EditableText), 'Nevsky');
            await tester.pump(SuggestCubit.pause);
            await tester.pumpAndSettle();
            expect(
              requests.where(
                (r) =>
                    r.url.path.startsWith('/v1/map') ||
                    r.url.path.startsWith('/v1/feature') ||
                    r.url.path == '/v1/cities' ||
                    r.url.queryParameters.containsKey('city'),
              ),
              isEmpty,
            );
          },
          () => MockClient((r) async {
            requests.add(r);
            if (r.url.path == '/v1/cities') return _json(_catalog);
            if (r.url.path == '/v1/suggest') return _json({'suggestions': []});
            if (r.url.path == '/v1/house') {
              expect(r.url.queryParameters['city'], 'samui');
              final value = fixtures[r.url.queryParameters['address']];
              if (value == null) return http.Response('', 404);
              return _json({
                'r_name': value.$2,
                'r_adress': value.$3,
                'city_id': 'samui',
                'feature_id': value.$1,
              });
            }
            if (r.url.path.startsWith('/v1/feature/')) {
              expect(r.url.queryParameters['city'], 'samui');
              final value = fixtures.values.singleWhere(
                (value) => r.url.path.endsWith(value.$1),
              );
              return _json({
                'id': value.$1,
                'name': value.$2,
                'address': value.$3,
                'city': 'samui',
                'status': 'metadata_only',
                'sources': [],
              });
            }
            return http.Response('', 404);
          }),
        );
      },
    );
  }

  test(
    'Old search response is not emitted after a switch and a new search',
    () async {
      final old = Completer<http.Response>();
      await http.runWithClient(
        () async {
          final bloc = HouseBloc();
          bloc.add(SearchHouseEvent('Петербург'));
          await Future<void>.delayed(Duration.zero);
          bloc.add(const ResetHouseSearch());
          bloc.add(SearchHouseEvent('Самуи', city: 'samui'));
          await Future<void>.delayed(const Duration(milliseconds: 20));
          old.complete(_json({'r_name': 'Петербург', 'r_adress': '1'}));
          await Future<void>.delayed(const Duration(milliseconds: 20));
          expect(bloc.state.houseData?.name, 'Самуи');
          expect(bloc.state.houseData?.cityId, 'samui');
          await bloc.close();
        },
        () => MockClient(
          (r) async => r.url.queryParameters['city'] == 'samui'
              ? _json({
                  'r_name': 'Самуи',
                  'r_adress': '2',
                  'city_id': 'samui',
                  'feature_id': 'samui-osm-n1',
                })
              : old.future,
        ),
      );
    },
  );

  test('Suggestions are scoped by city and reject delayed results', () async {
    final old = Completer<http.Response>();
    final requests = <Uri>[];
    await http.runWithClient(
      () async {
        final cubit = SuggestCubit();
        cubit.type('house');
        await Future<void>.delayed(const Duration(milliseconds: 210));
        cubit.changeCity('samui');
        cubit.type('house');
        await Future<void>.delayed(const Duration(milliseconds: 210));
        old.complete(
          _json({
            'suggestions': [
              {'type': 'house', 'title': 'Old', 'subtitle': '', 'query': 'old'},
            ],
          }),
        );
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(cubit.state.items.single.title, 'New');
        expect(requests.length, 2);
        expect(requests.last.queryParameters['city'], 'samui');
        await cubit.close();
      },
      () => MockClient((request) async {
        requests.add(request.url);
        if (request.url.queryParameters['city'] != 'samui') return old.future;
        return _json({
          'suggestions': [
            {'type': 'house', 'title': 'New', 'subtitle': '', 'query': 'new'},
          ],
        });
      }),
    );
  });

  test('Samui metadata cannot accidentally start legacy illustration or purpose generation', () {
    final house = HouseData.fromJson({
      'r_name': 'Object',
      'r_adress': 'Samui',
      'r_architect': 'Confirmed',
      'illustration': '/v1/illustration/wrong',
      'illustration_beta': '/v1/illustration/wrong/beta',
      'purpose_url': '/v1/purpose/wrong',
    }, cityId: 'samui');
    expect(house.cityId, 'samui');
    expect(house.architect, 'Confirmed');
    expect(house.illustration, isNull);
    expect(house.illustrationBeta, isNull);
    expect(house.purposeUrl, isNull);
  });

  test(
    'Polygon, multipolygon and point geometry decode into separate parts',
    () {
      const ring = [
        [100.0, 9.5],
        [100.1, 9.5],
        [100.1, 9.6],
        [100.0, 9.5],
      ];
      CityFeature read(String type, Object coords) => CityFeature.fromJson({
        'id': 'test',
        'geometry': {'type': type, 'coordinates': coords},
        'properties': {'source': 'OSM', 'has_info': false},
      });
      expect(read('Polygon', [ring]).rings.single.single.length, 4);
      expect(
        read('MultiPolygon', [
          [ring],
          [ring],
        ]).rings.length,
        2,
      );
      expect(read('Point', [100.06, 9.55]).point!.latitude, 9.55);
    },
  );

  testWidgets(
    'Map polygon opens metadata and research needs an explicit signed-in action',
    (tester) async {
      final city = City.fromJson(_samui);
      final requests = <http.Request>[];
      SharedPreferences.setMockInitialValues({
        'account.session': 'signed-in',
        'location.cities': json.encode(_catalog),
        'location.city': 'samui',
      });
      final account = await AccountCubit.load();
      final cities = await CityCubit.load();
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      var researching = false;
      var finished = false;
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            MultiBlocProvider(
              providers: [
                BlocProvider.value(value: account),
                BlocProvider.value(value: cities),
                BlocProvider(create: (_) => NavigatorBloc()),
              ],
              child: MaterialApp(
                home: Builder(
                  builder: (context) => CityMapPage(
                    city: city,
                    onOpen: (house) => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => HousePage(houseData: house),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pump();
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<MapContourLayer>(find.byType(MapContourLayer))
                .polygons,
            isNotEmpty,
          );
          await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Подробнее'));
          await tester.pumpAndSettle();
          expect(find.byType(HousePage), findsOneWidget);
          expect(find.text('Test building'), findsWidgets);
          await tester.scrollUntilVisible(
            find.text('Найти сведения'),
            180,
            scrollable: find.byType(Scrollable).last,
          );
          expect(find.text('Найти сведения'), findsOneWidget);
          expect(requests.where((r) => r.method == 'POST'), isEmpty);
          await Scrollable.ensureVisible(
            tester.element(find.text('Найти сведения')), alignment: .4,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Найти сведения').hitTestable());
          await tester.pumpAndSettle();
          expect(find.text('Ищу сведения'), findsOneWidget);
          expect(
            requests
                .where((r) => r.method == 'POST')
                .single
                .headers['Authorization'],
            'Bearer signed-in',
          );
          finished = true;
          await tester.pump(const Duration(seconds: 3));
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.text('Подтверждённый архитектор'),
            -180,
            scrollable: find.byType(Scrollable).last,
          );
          expect(find.text('Подтверждённый архитектор'), findsOneWidget);
          await _openBuildingSources(tester);
          await tester.scrollUntilVisible(
            find.text('Архитектор · Источник факта'),
            180,
            scrollable: find.byType(Scrollable).last,
          );
          expect(find.text('Архитектор · Источник факта'), findsOneWidget);
          expect(requests.where((r) => r.method == 'POST'), hasLength(1));
          Navigator.of(tester.element(find.text('Архитектор · Источник факта')))
              .pop();
          await tester.pumpAndSettle();
          // The map may pan to reveal the selected contour. Locate the exact
          // POI again after returning, rather than assuming the old camera.
          if (find.byType(HousePage).evaluate().isNotEmpty) {
            Navigator.of(tester.element(find.byType(HousePage))).pop();
            await tester.pumpAndSettle();
          }
          final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
          map.mapController!.move(const LatLng(9.551, 100.062), map.mapController!.camera.zoom);
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('feature-poi-1')));
          await tester.pumpAndSettle();
          expect(find.text('Test POI'), findsWidgets);
          expect(requests.where((r) => r.method == 'POST'), hasLength(1));
          await tester.pumpWidget(const SizedBox());
          await account.close();
          await cities.close();
        },
        () => MockClient((request) async {
          final path = request.url.path;
          if (!path.startsWith('/v1')) return http.Response('', 404);
          requests.add(request);
          expect(request.url.queryParameters['city'], 'samui');
          if (path == '/v1/map/features') {
            return _json({
              'type': 'FeatureCollection',
              'truncated': false,
              'features': [
                {
                  'type': 'Feature',
                  'id': 'building-1',
                  'geometry': {
                    'type': 'Polygon',
                    'coordinates': [
                      [
                        [100.059, 9.549],
                        [100.061, 9.549],
                        [100.061, 9.551],
                        [100.059, 9.551],
                        [100.059, 9.549],
                      ],
                    ],
                  },
                  'properties': {
                    'name': 'Test building',
                    'source': 'OSM',
                    'has_info': false,
                  },
                },
                {
                  'type': 'Feature',
                  'id': 'poi-1',
                  'geometry': {
                    'type': 'Point',
                    'coordinates': [100.062, 9.551],
                  },
                  'properties': {
                    'name': 'Test POI',
                    'source': 'OSM',
                    'has_info': false,
                  },
                },
              ],
            });
          }
          if (path.endsWith('/poi-1'))
            return _json({
              'id': 'poi-1',
              'city': 'samui',
              'name': 'Test POI',
              'status': 'metadata_only',
              'sources': [],
            });
          if (request.method == 'POST') researching = true;
          return _json({
            'id': 'building-1',
            'city': 'samui',
            'name': 'Test building',
            if (researching && !finished) 'stage': 'research',
            'status': finished
                ? 'partial'
                : researching
                ? 'researching'
                : 'metadata_only',
            'sources': [],
            if (finished)
              'info': {
                'architect': {
                  'value': 'Подтверждённый архитектор',
                  'source': {
                    'url': 'https://example.org/source',
                    'title': 'Источник факта',
                  },
                  'checked_at': '2026-12-30T12:00:00Z',
                },
              },
          }, researching && !finished ? 202 : 200);
        }),
      );
    },
  );
  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design: actual Samui suggestion opens by ID without old address lookup',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'location.cities': json.encode({
            'cities': [City.spb.toJson(), _liveSamui],
          }),
          'location.city': 'samui',
        });
        final requests = <http.Request>[];
        await http.runWithClient(
          () async {
            await launch(tester, width: 600, loadCities: true);
            expect(find.text('Примеры объектов на карте'), findsOneWidget);
            await tester.tap(
              find.byKey(const ValueKey('samui-example-$_namedId')),
            );
            await tester.pumpAndSettle();
            await tester.scrollUntilVisible(
              find.text('Дополнить карточку'),
              180,
              scrollable: find.byType(Scrollable).last,
            );
            expect(
              find.text('Дополнить карточку'),
              findsOneWidget,
            );
            Navigator.of(
              tester.element(find.text('Дополнить карточку')),
            ).pop();
            await tester.pumpAndSettle();
            requests.clear();
            await tester.enterText(find.byType(EditableText), 'Bonny');
            await tester.pump(SuggestCubit.pause);
            await tester.pumpAndSettle();
            final row = find.byKey(const ValueKey('suggestion-$_namedId'));
            final gesture = await tester.startGesture(
              tester.getCenter(row),
              kind: PointerDeviceKind.mouse,
            );
            // On web the field can lose focus while a mouse click is in flight.
            tester
                .widget<EditableText>(find.byType(EditableText))
                .focusNode
                .unfocus();
            await tester.pump();
            expect(row, findsOneWidget);
            await gesture.up();
            await tester.pumpAndSettle();
            await tester.pumpAndSettle();
            await tester.scrollUntilVisible(
              find.text('Дополнить карточку'),
              180,
              scrollable: find.byType(Scrollable).last,
            );
            expect(
              find.text('Дополнить карточку'),
              findsOneWidget,
            );
            await _openBuildingSources(tester);
            await tester.scrollUntilVisible(
              find.text('OpenStreetMap'),
              180,
              scrollable: find.byType(Scrollable).last,
            );
            expect(find.text('OpenStreetMap'), findsOneWidget);
            expect(find.textContaining('9.46582'), findsOneWidget);
            expect(requests.where((r) => r.url.path == '/v1/house'), isEmpty);
            expect(
              requests.where((r) => r.url.path == '/v1/feature/$_namedId'),
              hasLength(1),
            );
            expect(requests.where((r) => r.method != 'GET'), isEmpty);
          },
          () => MockClient((r) async {
            requests.add(r);
            if (r.url.path == '/v1/cities')
              return _json({
                'cities': [City.spb.toJson(), _liveSamui],
              });
            if (r.url.path == '/v1/city/houses')
              return _json({'houses': [], 'total': 0});
            if (r.url.path == '/v1/suggest') {
              expect(r.url.queryParameters['city'], 'samui');
              return _json({
                'suggestions': [
                  {
                    'type': 'house',
                    'title': 'Bonny hotel',
                    'subtitle': '',
                    'query': 'Bonny hotel',
                    'feature_id': _namedId,
                    'city_id': 'samui',
                    'name': 'Bonny hotel',
                    'address': '',
                  },
                ],
              });
            }
            if (r.url.path == '/v1/feature/$_namedId') return _json(_named);
            return http.Response('', 404);
          }),
        );
      },
    );
  }

  testWidgets(
    'Live Lamai polygon geometries open named and unnamed metadata cards',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'account.session': 'signed-in',
        'location.cities': json.encode({
          'cities': [City.spb.toJson(), _liveSamui],
        }),
        'location.city': 'samui',
      });
      final account = await AccountCubit.load();
      final cities = await CityCubit.load();
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            MultiBlocProvider(
              providers: [
                BlocProvider.value(value: account),
                BlocProvider.value(value: cities),
                BlocProvider(create: (_) => NavigatorBloc()),
              ],
              child: MaterialApp(
                home: Builder(
                  builder: (context) => CityMapPage(
                    city: cities.state,
                    onOpen: (house) => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => HousePage(houseData: house),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('samui-area-Ламай')));
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pumpAndSettle();
          final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
          final controller = map.mapController!;
          expect(controller.camera.zoom, greaterThanOrEqualTo(15));
          final zoomBefore = controller.camera.zoom;
          await tester.tap(find.byKey(const ValueKey('map-zoom-in')));
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pumpAndSettle();
          expect(controller.camera.zoom, greaterThan(zoomBefore));
          await tester.tap(find.byKey(const ValueKey('map-zoom-out')));
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pumpAndSettle();
          for (final fixture in [_named, _unnamed]) {
            final point = LatLng(
              fixture['lat'] as double,
              fixture['lon'] as double,
            );
            controller.move(point, 18);
            await tester.pump(const Duration(milliseconds: 400));
            await tester.pumpAndSettle();
            await tester.tapAt(
              tester.getTopLeft(find.byType(FlutterMap)) +
                  controller.camera.latLngToScreenOffset(point),
            );
            await tester.pumpAndSettle();
            await tester.tap(find.text('Подробнее'));
            await tester.pumpAndSettle();
            if (fixture == _named) {
              expect(find.byType(HousePage), findsOneWidget);
              expect(find.text('Bonny hotel'), findsWidgets);
              await tester.scrollUntilVisible(
                find.text('Найти сведения'),
                180,
                scrollable: find.byType(Scrollable).last,
              );
              expect(find.text('Найти сведения'), findsOneWidget);
            } else {
              expect(find.byType(HousePage), findsOneWidget);
              expect(find.text('Здание без названия'), findsWidgets);
              expect(find.text('Найти сведения'), findsNothing);
              expect(find.text('unidentified_building'), findsNothing);
            }
            await _openBuildingSources(tester);
            await tester.scrollUntilVisible(
              find.text('OpenStreetMap'),
              180,
              scrollable: find.byType(Scrollable).last,
            );
            expect(find.text('OpenStreetMap'), findsOneWidget);
            Navigator.of(tester.element(find.text('OpenStreetMap'))).pop();
            await tester.pumpAndSettle();
          }
          expect(calls.where((r) => r.method != 'GET'), isEmpty);
          expect(
            calls.where((r) => r.url.path == '/v1/feature/$_namedId'),
            hasLength(1),
          );
          expect(
            calls.where((r) => r.url.path == '/v1/feature/$_unnamedId'),
            hasLength(1),
          );
          await tester.pumpWidget(const SizedBox());
          await account.close();
          await cities.close();
        },
        () => MockClient((r) async {
          if (!r.url.path.startsWith('/v1')) return http.Response('', 404);
          calls.add(r);
          if (r.url.path == '/v1/map/features') return _json(_realMap);
          if (r.url.path == '/v1/feature/$_namedId') return _json(_named);
          if (r.url.path == '/v1/feature/$_unnamedId') return _json(_unnamed);
          return http.Response('', 404);
        }),
      );
    },
  );
}

Future<void> _openBuildingSources(WidgetTester tester) async {
  final disclosure = find.byKey(const ValueKey('building-data-disclosure'));
  await tester.scrollUntilVisible(
    disclosure,
    180,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.ensureVisible(disclosure);
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: disclosure,
      matching: find.text('Об источниках и данных'),
    ),
  );
  await tester.pumpAndSettle();
}
