import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:steriaf/ui/widgets/map_contour_layer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/city/city_identity.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/suggest/suggest_repository.dart';
import 'package:steriaf/main.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/house_map.dart';
import 'package:steriaf/ui/widgets/metropolis_house_loader.dart';

import 'launch.dart';
import 'metropolises_test.dart' as older;

const nyc = {
  'id': 'nyc',
  'name': 'Нью-Йорк',
  'lat': 40.758,
  'lon': -73.985,
  'zoom': 13,
  'bounds': [-74.03, 40.68, -73.90, 40.89],
  'footprints': true,
  'coverage': 'Манхэттен (Manhattan)',
  'coverage_note': 'Исторические районы и памятники LPC. Не весь город.',
  'building_count': 45014,
  'snapshot': '2026-12-31T00:00:00Z',
  'research_enabled': false,
  'purpose_search_enabled': false,
  'photo_search_enabled': true,
  'auto_photo_enabled': false,
  'illustration_enabled': false,
};

final fixture = jsonDecode(
  File('test/fixtures/nyc-manhattan.json').readAsStringSync(),
) as Map<String, dynamic>;
final houses = (fixture['houses'] as List).cast<Map<String, dynamic>>();
final features = (fixture['features'] as List).cast<Map<String, dynamic>>();
const empire = 'nyc-oti-778052';
const ordinary = 'nyc-oti-830792';
const rear = 'nyc-oti-397738';
const unmatched = 'nyc-oti-504294';

Map<String, dynamic> catalog({
  bool include = true,
  Map<String, dynamic>? custom,
}) => {
  'cities': [...older.catalog()['cities'] as List, if (include) custom ?? nyc],
};
Map<String, dynamic> house(String id) =>
    houses.singleWhere((h) => h['feature_id'] == id);
Map<String, dynamic> feature(String id) =>
    features.singleWhere((f) => f['id'] == id);
String title(String id) => house(id)['r_name'] as String;
String address(String id) => house(id)['r_adress'] as String;
String idForQuery(String query) {
  final q = query.toLowerCase();
  if (q.contains('leroy')) return ordinary;
  if (q.contains('rear')) return rear;
  if (q.contains('82')) return unmatched;
  return empire;
}

Map<String, dynamic> detail(String id) => {
  'city': 'nyc',
  'id': id,
  'name': title(id),
  'address': address(id),
  'status': id == unmatched ? 'metadata_only' : 'partial',
  'house': {
    ...house(id),
    // A server may report identity-related approximate mode details even
    // while both drawing capabilities are disabled for this city.
    'illustration_approximate_reason': 'unidentified_building',
  },
  'info': house(id)['research_info'],
  'building_facts': house(id)['building_facts'],
  'lat': house(id)['lat'],
  'lon': house(id)['lon'],
  // A free photo requires an explicit click; this fixture never starts it.
  'photo_status': 'available',
  'photo_search_available': true,
  'purpose_search_available': false,
  'sources': [
    {'url': NycSources.footprints.toString(), 'title': 'NYC Open Data · OTI'},
    if (id != unmatched)
      {'url': NycSources.landmarks.toString(), 'title': 'NYC Open Data · LPC'},
  ],
};

http.Response response(http.Request r) {
  final city = r.url.queryParameters['city'];
  final path = r.url.path;
  if (path == '/v1/cities') return older.jsonResponse(catalog());
  if (city != 'nyc') return older.response(r);
  if (path == '/v1/city/houses') {
    return older.jsonResponse({
      'houses': houses.take(3).toList(),
      'total': 10044,
    });
  }
  if (path == '/v1/suggest') {
    final id = idForQuery(r.url.queryParameters['q'] ?? '');
    return older.jsonResponse({
      'suggestions': [
        {
          'type': 'house',
          'title': title(id),
          'subtitle': address(id),
          'query': title(id),
          'city_id': 'nyc',
          'feature_id': id,
        },
      ],
    });
  }
  if (path == '/v1/house') {
    return older.jsonResponse(
      house(idForQuery(r.url.queryParameters['address'] ?? '')),
    );
  }
  if (path == '/v1/map/features') {
    return older.jsonResponse({
      'type': 'FeatureCollection',
      'features': features,
      'truncated': false,
    });
  }
  if (path.startsWith('/v1/feature/')) {
    final id = r.url.pathSegments.last;
    if (houses.any((h) => h['feature_id'] == id))
      return older.jsonResponse(detail(id));
  }
  if (path == '/v1/house/nearby') {
    final id = r.url.queryParameters['feature_id']!;
    return older.jsonResponse({
      'house': house(id),
      'nearby': [
        {...house(id == empire ? ordinary : empire), 'distance_m': 600},
      ],
    });
  }
  if (path == '/v1/architect')
    return older.jsonResponse({
      'identity_status': 'unresolved_source_label',
      'biography_status': 'unavailable',
      'attribution': 'source_reported_labels',
      'works': [house(empire)],
    });
  return http.Response('', 404);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('NYC advertised pack and rollback preserve four old cities', () async {
    SharedPreferences.setMockInitialValues({});
    bool include = false;
    Map<String, dynamic>? custom;
    await http.runWithClient(
      () async {
        final cubit = await CityCubit.load();
        await cubit.refresh();
        expect(cubit.cities.map((c) => c.id), [
          'spb',
          'samui',
          'msk',
          'bangkok',
        ]);
        include = true;
        custom = {...nyc, 'snapshot': 'bad', 'building_count': 0};
        await cubit.refresh();
        expect(cubit.cities.map((c) => c.id), [
          'spb',
          'samui',
          'msk',
          'bangkok',
        ]);
        custom = null;
        await cubit.refresh();
        expect(cubit.cities.map((c) => c.id), [
          'spb',
          'samui',
          'msk',
          'bangkok',
          'nyc',
        ]);
        await cubit.choose(cubit.cities.singleWhere((c) => c.id == 'samui'));
        await cubit.choose(cubit.cities.singleWhere((c) => c.id == 'nyc'));
        expect(cubit.state.coverageLabel, NycSources.coverage);
        expect(cubit.state.buildingCount, 45014);
        await cubit.setMetropolises(false);
        expect(cubit.state.id, 'samui');
        expect(cubit.cities.map((c) => c.id), ['spb', 'samui']);
        await cubit.setMetropolises(true);
        expect(cubit.state.id, 'nyc');
        await cubit.setEnabled(false);
        expect(cubit.state.id, 'spb');
        await cubit.setEnabled(true);
        expect(cubit.state.id, 'nyc');
        include = false;
        await cubit.refresh();
        expect(cubit.state.id, 'samui');
        await cubit.close();
      },
      () => MockClient(
        (r) async =>
            older.jsonResponse(catalog(include: include, custom: custom)),
      ),
    );
  });

  test(
    'NYC canonical source facts preserve ranges, unknown and historic use',
    () {
      final landmark = HouseData.fromJson(house(empire), cityId: 'nyc');
      expect(landmark.metropolis, isTrue);
      expect(landmark.year, '1929 - 1931');
      expect(
        landmark.accuracy('years')!.confidence,
        BuildingFactConfidence.sourceReported,
      );
      expect(
        landmark.accuracy('years')!.sources.single.precision,
        'construction_year_range',
      );
      expect(landmark.hasAiFound, isFalse);
      expect(landmark.hasSourceReported, isTrue);
      expect(landmark.purpose!.now, isEmpty);
      expect(landmark.purpose!.was, 'Commercial, offices');
      expect(
        landmark.fact('historical_secondary_use')!.value,
        'Commercial, offices and stores',
      );
      expect(
        landmark.fact('historical_address')!.value,
        '350 Fifth Avenue, Manhattan',
      );
      expect(landmark.architectOrBuilder, isTrue);
      expect(landmark.architectHasWorks, isTrue);
      expect(landmark.photo, isNull);
      expect(landmark.illustration, isNull);
      final fact = buildingCardFacts(
        landmark,
        landmark.purpose,
      ).singleWhere((f) => f.field == 'architect');
      expect(fact.title, 'Архитекторы или строители');
      final uncertain = HouseData.fromJson(house(rear), cityId: 'nyc');
      expect(uncertain.year, 'Pre-1854');
      expect(uncertain.architect, isEmpty);
      expect(uncertain.style, isEmpty);
      final unknown = HouseData.fromJson(house(unmatched), cityId: 'nyc');
      expect(unknown.address, contains('82 ST'));
      expect(
        unknown.accuracy('years')!.confidence,
        BuildingFactConfidence.unknown,
      );
      expect(unknown.purpose!.was, isEmpty);
    },
  );

  test(
    'NYC search, suggestion, nearby and OAuth only use scoped OTI identities',
    () async {
      SharedPreferences.setMockInitialValues({
        'location.cities': json.encode(catalog()),
      });
      final requests = <http.Request>[];
      await http.runWithClient(
        () async {
          for (final query in [
            '350 5th Ave',
            '350 Fifth Avenue, Manhattan',
            'Empire State Building',
          ]) {
            final found = await HouseRepository().search(query, city: 'nyc');
            expect(found.featureId, empire);
            expect(found.cityId, 'nyc');
            expect(
              (await SuggestRepository().suggest(
                query,
                city: 'nyc',
              )).single.featureId,
              empire,
            );
          }
          final landmark = HouseData.fromJson(house(empire), cityId: 'nyc');
          final nearby = await HouseRepository().surroundings(landmark);
          expect(nearby.house.featureId, empire);
          expect(nearby.nearby.single.house.featureId, ordinary);
          expect(
            (await HouseRepository().works(
              landmark.architect!,
              city: 'nyc',
            )).single.featureId,
            empire,
          );
          final cubit = await CityCubit.load();
          expect(
            (await restoreFeatureSignInTarget(
              cubit,
              Uri.parse(landmark.signInTarget!),
            ))?.id,
            empire,
          );
          expect(
            await restoreFeatureSignInTarget(
              cubit,
              Uri.parse('steria-feature://nyc/msk-osm-way-1'),
            ),
            isNull,
          );
          expect(
            await restoreFeatureSignInTarget(
              cubit,
              Uri.parse('steria-feature://nyc/nyc-osm-way-1'),
            ),
            isNull,
          );
          expect(
            await restoreFeatureSignInTarget(
              cubit,
              Uri.parse('steria-feature://nyc/nyc-oti-0'),
            ),
            isNull,
          );
          final before = requests.length;
          await expectLater(
            CityFeatureRepository().detail('nyc', 'nyc-osm-way-1'),
            throwsFormatException,
          );
          await expectLater(
            CityFeatureRepository().detail('nyc', empire, session: 'fixture'),
            throwsA(isA<FeatureRequestFailure>()),
          );
          await expectLater(
            CityFeatureRepository().detail(
              'nyc',
              empire,
              session: 'fixture',
              purposeOnly: true,
            ),
            throwsA(isA<FeatureRequestFailure>()),
          );
          expect(requests, hasLength(before));
          expect(requests.where((r) => r.method != 'GET'), isEmpty);
          await cubit.close();
        },
        () => MockClient((r) async {
          requests.add(r);
          return response(r);
        }),
      );
    },
  );

  test(
    'NYC rejects wrong city search and non-OTI suggestions and map contours',
    () async {
      await http.runWithClient(
        () async {
          await expectLater(
            HouseRepository().search('350 Fifth Avenue', city: 'nyc'),
            throwsFormatException,
          );
          expect(
            await SuggestRepository().suggest('350 Fifth Avenue', city: 'nyc'),
            isEmpty,
          );
          expect(
            (await CityFeatureRepository().features('nyc', [
              -74,
              40.7,
              -73.9,
              40.8,
            ], 16)).features,
            isEmpty,
          );
        },
        () => MockClient((r) async {
          if (r.url.path == '/v1/house')
            return older.jsonResponse({
              ...house(empire),
              'feature_id': 'msk-osm-way-1',
            });
          if (r.url.path == '/v1/suggest')
            return older.jsonResponse({
              'suggestions': [
                {
                  'type': 'house',
                  'title': 'Other',
                  'subtitle': '',
                  'query': 'Other',
                  'city_id': 'msk',
                  'feature_id': 'msk-osm-way-1',
                },
                {
                  'type': 'house',
                  'title': 'Wrong namespace',
                  'subtitle': '',
                  'query': 'Wrong',
                  'city_id': 'nyc',
                  'feature_id': 'nyc-osm-way-1',
                },
              ],
            });
          return older.jsonResponse({
            'features': [
              {...feature(empire), 'id': 'nyc-osm-way-1'},
            ],
          });
        }),
      );
    },
  );

  for (final design in ['glass', 'classic']) {
    for (final theme in ['light', 'dark']) {
      testWidgets(
        '$design $theme: NYC city, names, address, open same card and unknown contour',
        (tester) async {
          SharedPreferences.setMockInitialValues({
            'appearance.design': design,
            'appearance.animations': false,
            'appearance.themeMode': theme,
            'location.city': 'spb',
            'location.cities': json.encode(catalog()),
            'account.session': 'owner',
          });
          final requests = <http.Request>[];
          await http.runWithClient(
            () async {
              await launch(
                tester,
                width: theme == 'light' ? 320 : 390,
                loadCities: true,
              );
              await older.choose(tester, 'Нью-Йорк');
              expect(find.text('Здания Нью-Йорка'), findsOneWidget);
              expect(find.text('Здания Петербурга'), findsNothing);
              await tester.tap(find.text('Дополнительная информация'));
              await tester.pumpAndSettle();
              expect(find.text(NycSources.coverage), findsOneWidget);
              expect(find.text(NycSources.scope), findsOneWidget);
              expect(find.text(NycSources.credit), findsOneWidget);
              await tester.tap(find.text('Дополнительная информация'));
              await tester.pumpAndSettle();

              Future<void> openBySearch(String query, String id) async {
                final field = find.byType(EditableText);
                await tester.tap(field);
                await tester.enterText(field, query);
                await tester.pump(const Duration(milliseconds: 300));
                await tester.pumpAndSettle();
                final row = find.byKey(ValueKey('suggestion-$id'));
                expect(row, findsOneWidget);
                await tester.tap(row);
                await tester.pumpAndSettle();
                expect(find.byType(MetropolisHouseLoader), findsOneWidget);
                expect(find.byType(BuildingCardFacts), findsOneWidget);
                expect(find.text('ИИ Бета'), findsNothing);
                expect(find.text('Нарисовать'), findsNothing);
                expect(tester.takeException(), isNull);
              }

              Future<void> back() async {
                Navigator.of(tester.element(find.byType(MetropolisHouseLoader)))
                    .pop();
                await tester.pumpAndSettle();
              }

              Future<void> reveal(Finder finder) async {
                if (finder.evaluate().isEmpty) {
                  await tester.scrollUntilVisible(
                    finder,
                    160,
                    scrollable: find.byType(Scrollable).first,
                  );
                }
                await tester.ensureVisible(finder.first);
                await tester.pumpAndSettle();
              }

              await openBySearch('350 Fifth Avenue', empire);
              expect(find.text('Рисование пока недоступно для этого города.'), findsOneWidget);
              expect(find.text('Для рисунка по описанию нужно однозначно определить здание.'), findsNothing);
              final facts = tester.widget<BuildingCardFacts>(
                find.byType(BuildingCardFacts),
              );
              expect(facts.house.year, '1929 - 1931');
              expect(facts.house.purpose!.now, isEmpty);
              expect(facts.house.purpose!.was, 'Commercial, offices');
              await reveal(find.byType(HouseMap));
              expect(
                find.descendant(
                  of: find.byType(HouseMap),
                  matching: find.text(NycSources.credit),
                ),
                findsOneWidget,
              );
              await reveal(find.text('Об источниках и данных'));
              await tester.tap(find.text('Об источниках и данных'));
              await tester.pumpAndSettle();
              expect(find.text(NycSources.scope), findsOneWidget);
              expect(
                find.text('Commercial, offices and stores'),
                findsOneWidget,
              );
              await back();
              await openBySearch('32 Leroy Street', ordinary);
              expect(
                tester
                    .widget<BuildingCardFacts>(find.byType(BuildingCardFacts))
                    .house
                    .year,
                '1889 - 1890',
              );
              await back();

              // The exact real polygon is visible on the shared map, not a
              // hand-authored NYC-only preview; open an unmatched contour.
              await tester.tap(find.text('Карта').last);
              await tester.pumpAndSettle();
              await tester.pump(const Duration(milliseconds: 400));
              await tester.pumpAndSettle();
              final map = find.byType(FlutterMap).first;
              final layer = find.byType(MapContourLayer);
              final point = LatLng(
                house(unmatched)['lat'] as double,
                house(unmatched)['lon'] as double,
              );
              tester.widget<FlutterMap>(map).mapController!.move(point, 17);
              await tester.pump(const Duration(milliseconds: 400));
              await tester.pumpAndSettle();
              final camera = MapCamera.of(tester.element(layer.first));
              expect(
                tester
                    .widget<MapContourLayer>(layer.first)
                    .polygons
                    .any((p) => p.hitValue == unmatched),
                isTrue,
              );
              // One short line over the map, every source a tap away.
              expect(find.text('© OpenStreetMap'), findsOneWidget);
              await tester.tap(find.byKey(const ValueKey('map-credits')));
              await tester.pumpAndSettle();
              expect(find.byKey(const ValueKey('map-credit-osm')), findsOneWidget);
              expect(find.text(NycSources.credit), findsOneWidget);
              await tester.sendKeyEvent(LogicalKeyboardKey.escape);
              await tester.pumpAndSettle();
              expect(find.text(NycSources.credit), findsNothing);
              await tester.tapAt(
                tester.getTopLeft(map) + camera.latLngToScreenOffset(point),
              );
              await tester.pumpAndSettle();
              expect(find.byKey(const ValueKey('map-preview-details')), findsOneWidget);
              await tester.tap(find.byKey(const ValueKey('map-preview-details')));
              await tester.pumpAndSettle();
              final current = tester
                  .widget<BuildingCardFacts>(find.byType(BuildingCardFacts))
                  .house;
              expect(current.featureId, unmatched);
              expect(current.hasCanonicalFacts, isTrue);
              expect(current.year, isEmpty);
              expect(current.architect, isEmpty);
              expect(current.style, isEmpty);
              expect(
                find.byKey(const ValueKey('building-sheet-completion')),
                findsOneWidget,
              );
              final completion=find.byKey(const ValueKey('building-sheet-completion'));
              await tester.ensureVisible(completion);
              await tester.pumpAndSettle();
              expect(completion.hitTestable(),findsOneWidget);
              await tester.tap(completion);
              await tester.pumpAndSettle();
              expect(find.byKey(const ValueKey('building-sheet-step-back')),findsOneWidget);
              expect(find.text('Дополнить карточку'),findsWidgets);
              expect(find.textContaining('Архитектор'),findsWidgets);
              expect(find.text('Стиль'),findsWidgets);
              expect(find.text('Нарисовать'), findsNothing);
              await tester.tap(find.byKey(const ValueKey('building-sheet-step-back')));
              await tester.pumpAndSettle();
              expect(find.byType(BuildingCardFacts),findsOneWidget);
              expect(tester.widget<BuildingCardFacts>(find.byType(BuildingCardFacts)).house.featureId,unmatched);
              expect(find.text('Нарисовать'), findsNothing);
              expect(requests.where((r) => r.method != 'GET'), isEmpty);
              expect(
                requests.where(
                  (r) => r.url.queryParameters['auto_photo'] == '1',
                ),
                isEmpty,
              );
              expect(
                requests.where(
                  (r) => r.url.path.startsWith('/v1/illustration/'),
                ),
                isEmpty,
              );
              expect(tester.takeException(), isNull);
            },
            () => MockClient((r) async {
              requests.add(r);
              return response(r);
            }),
          );
        },
      );
    }
  }
}
