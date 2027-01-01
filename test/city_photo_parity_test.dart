import 'building_detail_navigation.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/main.dart' show restoreFeatureSignInTarget;
import 'package:steriaf/ui/widgets/house_picture_switch.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/picture_viewer.dart';
import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/ui/widgets/house_map.dart';
import 'package:steriaf/ui/widgets/metropolis_house_loader.dart';
import 'package:steriaf/ui/widgets/feature_house_loader.dart';

import 'launch.dart';
import 'metropolises_test.dart' as fixture;

String imageId(String city, String id) =>
    '$city-${sha256.convert(utf8.encode('$city/$id')).toString().substring(0, 16)}';
Map<String, dynamic> house(String city, {bool photo = false, String? id}) {
  final building = id ?? fixture.id(city);
  final image = imageId(city, building);
  return {
    ...fixture.house(city),
    'feature_id': building,
    'r_name': 'Parity $city',
    if (photo) ...{
      'photo': {
        'url': '/v1/photo/$image',
        'page': 'https://commons.wikimedia.org/wiki/File:Fixture.jpg',
        'author': 'Fixture author',
        'license': 'CC BY-SA 4.0',
      },
      'illustration': '/v1/illustration/$image?v=2',
      'illustration_beta': '/v1/illustration/$image/beta?v=1',
    },
  };
}

Map<String, dynamic> catalog() => {
  'cities': [
    for (final city in fixture.catalog()['cities'])
      {
        ...city as Map,
        if (city['id'] != 'spb') ...{
          'photo_search_enabled': true,
          'illustration_enabled': true,
        },
      },
  ],
};

void main() {
  test(
    'exact matching feature photo paths never cross cities or buildings',
    () {
      for (final city in ['samui', 'msk', 'bangkok']) {
        final data = HouseData.fromJson(house(city, photo: true), cityId: city);
        expect(data.photo, isNotNull);
        expect(
          data.illustrationBeta,
          contains(imageId(city, fixture.id(city))),
        );
        final wrong = HouseData.fromJson({
          ...house(city, photo: true),
          'feature_id': '$city-osm-way-99',
        }, cityId: city);
        expect(wrong.photo, isNull);
        expect(wrong.illustration, isNull);
        final saved = MyDrawing.fromJson({
          'house': house(city, photo: true),
          'status': 'drawing',
          'at': '2026-12-30T10:00:00Z',
        });
        expect(saved.house.cityId, city);
        expect(saved.house.featureId, fixture.id(city));
      }
    },
  );
  test(
    'OAuth return resolves only the exact enabled city and feature',
    () async {
      SharedPreferences.setMockInitialValues({
        'location.cities': json.encode(catalog()),
        'location.city': 'spb',
      });
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          final cities = await CityCubit.load();
          for (final city in ['msk', 'bangkok', 'samui']) {
            final event = await restoreFeatureSignInTarget(
              cities,
              Uri.parse('steria-feature://$city/${fixture.id(city)}'),
            );
            expect(event, isNotNull);
            expect(cities.state.id, city);
          }
          expect(
            await restoreFeatureSignInTarget(
              cities,
              Uri.parse('steria-feature://samui/msk-osm-way-42'),
            ),
            isNull,
          );
          await cities.setMetropolises(false);
          expect(
            await restoreFeatureSignInTarget(
              cities,
              Uri.parse('steria-feature://msk/msk-osm-way-42'),
            ),
            isNull,
          );
          expect(cities.state.id, 'samui');
          expect(calls.every((r) => r.method == 'GET'), isTrue);
          await cities.close();
        },
        () => MockClient((r) async {
          calls.add(r);
          return fixture.jsonResponse(catalog());
        }),
      );
    },
  );

  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design: saved drawings restore each city without new paid requests',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'location.cities': json.encode(catalog()),
          'location.city': 'spb',
          'account.session': 'owner',
        });
        final calls = <http.Request>[];
        await http.runWithClient(
          () async {
            await launch(tester, width: 390, loadCities: true);
            await tester.tap(find.text('Настройки').last);
            await tester.pumpAndSettle();
            final item = find.text('Мои рисунки');
            if(item.evaluate().isEmpty) await tester.scrollUntilVisible(item,120,scrollable:find.byType(Scrollable).hitTestable().first);
            await tester.ensureVisible(item);
            await tester.pumpAndSettle();
            if(item.hitTestable().evaluate().isEmpty) {
              await tester.scrollUntilVisible(item.hitTestable(),120,scrollable:find.byType(Scrollable).hitTestable().first);
              await tester.pumpAndSettle();
            }
            expect(item.hitTestable(), findsOneWidget);
            await tester.tap(item.hitTestable());
            await tester.pumpAndSettle();
            for (final city in ['msk', 'bangkok', 'samui']) {
              final row = find.text('Parity $city');
              await tester.ensureVisible(row);
              await tester.tap(row);
              await tester.pumpAndSettle();
              final loader = find.byType(
                city == 'samui' ? FeatureHouseLoader : MetropolisHouseLoader,
              );
              expect(loader, findsOneWidget);
              expect(tester.element(loader).read<CityCubit>().state.id, city);
              expect(calls.where((r) => r.method == 'POST'), isEmpty);
              expect(
                calls.where(
                  (r) => r.url.path == '/v1/feature/${fixture.id(city)}',
                ),
                isNotEmpty,
              );
              expect(
                calls.where(
                  (r) => r.url.path.startsWith(
                    '/v1/illustration/${imageId(city, fixture.id(city))}',
                  ),
                ),
                isNotEmpty,
              );
              Navigator.of(tester.element(loader)).pop();
              await tester.pumpAndSettle();
            }
          },
          () => MockClient((r) async {
            calls.add(r);
            if (r.url.path == '/v1/cities')
              return fixture.jsonResponse(catalog());
            if (r.url.path == '/v1/illustrations/mine')
              return fixture.jsonResponse({
                'drawings': [
                  for (final city in ['msk', 'bangkok', 'samui'])
                    {
                      'house': house(city, photo: true),
                      'status': 'ready',
                      'at': '2026-12-30T10:00:00Z',
                    },
                ],
              });
            if (r.url.path.startsWith('/v1/illustration/'))
              return http.Response('', 204);
            final city = r.url.queryParameters['city'];
            if (city != null && r.url.path == '/v1/feature/${fixture.id(city)}')
              return fixture.jsonResponse({
                ...fixture.detail(city),
                'house': house(city, photo: true),
                'photo_status': 'ready',
              });
            if (r.url.path == '/v1/city/houses')
              return fixture.jsonResponse({'houses': [], 'total': 0});
            return http.Response('', 404);
          }),
        );
      },
    );
    testWidgets('$design: unsigned visitor sees no photo action or photo sign in', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design,
        'appearance.animations': false,
        'location.cities': json.encode(catalog()),
        'location.city': 'msk',
      });
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await launch(tester, width: 390, loadCities: true);
          await tester.tap(find.text('Parity msk'));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('city-photo-lookup')), findsNothing);
          expect(find.text('Найти фото'), findsNothing);
          expect(find.text('Проверить Commons и найти фото'), findsNothing);
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == '/v1/cities')
            return fixture.jsonResponse(catalog());
          if (r.url.path == '/v1/auth')
            return fixture.jsonResponse({
              'providers': ['yandex'],
            });
          if (r.url.path == '/v1/city/houses')
            return fixture.jsonResponse({
              'houses': [house('msk')],
              'total': 1,
            });
          if (r.url.path == '/v1/feature/${fixture.id('msk')}')
            return fixture.jsonResponse({
              ...fixture.detail('msk'),
              'house': house('msk'),
              'photo_status': 'not_tried',
              'photo_search_available': true,
            });
          return http.Response('', 404);
        }),
      );
    });
  }

  for (final city in ['msk', 'bangkok', 'samui']) {
    for (final design in ['glass', 'classic']) {
      testWidgets(
        '$city $design: published photo read and same drawing switch + nearby',
        (tester) async {
          SharedPreferences.setMockInitialValues({
            'appearance.design': design,
            'appearance.animations': false,
            'appearance.themeMode': design == 'glass' ? 'dark' : 'light',
            'location.cities': json.encode(catalog()),
            'location.city': city,
            'account.session': 'owner',
          });
          final calls = <http.Request>[];
          const photoStatus = 'ready';
          var draws = 0;
          final png = base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
          );
          Map<String, dynamic> detail() => {
            ...fixture.detail(city),
            'house': house(city, photo: photoStatus == 'ready'),
            'photo_status': photoStatus,
            'photo_search_available': photoStatus == 'not_tried',
            if (photoStatus == 'searching') 'photo_stage': 'photos',
          };
          Future<void> reveal(Finder target) => revealBuildingFact(tester, target);

          await http.runWithClient(
            () async {
              await launch(
                tester,
                width: design == 'glass' ? 320 : 390,
                loadCities: true,
              );
              await tester.tap(find.text('Parity $city').first);
              await tester.pumpAndSettle();
              expect(find.text('Найти фото'), findsNothing);
              expect(calls.where((r) => r.method == 'POST'), isEmpty);
              final loader = find.byType(
                city == 'samui' ? FeatureHouseLoader : MetropolisHouseLoader,
              );
              expect(draws, 0);
              final list = find
                  .descendant(of: loader, matching: find.byType(Scrollable))
                  .first;
              tester.state<ScrollableState>(list).position.jumpTo(0);
              await tester.pumpAndSettle();
              // The canonical full card offers only ready variants in the
              // switch. Opening the drawing-kind chooser remains read-only.
              expect(find.byType(HousePictureSwitch), findsNothing);
              await tester.tap(find.byKey(const ValueKey('map-building-draw')));
              await tester.pumpAndSettle();
              expect(draws, 0);
              expect(calls.where((r) => r.method == 'POST'), isEmpty);
              final beta = find.byKey(const ValueKey('draw-beta'));
              expect(beta, findsOneWidget);
              await tester.tap(beta);
              await tester.pumpAndSettle();
              expect(draws, 1);
              final switcher = find.byType(HousePictureSwitch);
              expect(switcher, findsOneWidget);
              expect(tester.widget<HousePictureSwitch>(switcher).selected, PictureChoice.beta);
              expect(find.descendant(of: switcher, matching: find.text('ИИ Бета')), findsOneWidget);
              // The new separate action may be lower in the header. Return
              // to the image before testing the viewer's actual tap.
              tester.state<ScrollableState>(list).position.jumpTo(0);
              await tester.pumpAndSettle();
              final photoCredit = find.textContaining(
                'Фото карточки: Fixture author',
              );
              // Photo credit remains in the full drawing viewer; the card
              // keeps its ordinary PhotoAttribution below the facts.
              expect(find.text('Создано ИИ Бета · примерный вид'), findsOneWidget);
              final open = find.byWidgetPredicate((widget) =>
                widget is SteriaPressable && widget.label == 'Открыть целиком').hitTestable();
              // Align below the fixed Glass back button, not at y=0.
              await Scrollable.ensureVisible(
                tester.element(open),
                alignment: .25,
              );
              await tester.pumpAndSettle();
              expect(
                open.hitTestable(),
                findsOneWidget,
                reason:
                    'viewer center ${tester.getCenter(open)}; size ${tester.getSize(open)}',
              );
              await tester.tap(open);
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 300));
              final viewer = find.byType(PictureViewer);
              expect(viewer, findsOneWidget);
              expect(
                find.descendant(of: viewer, matching: photoCredit),
                findsOneWidget,
              );
              expect(
                find.descendant(
                  of: viewer,
                  matching: find.text('Создано ИИ Бета · примерный вид'),
                ),
                findsOneWidget,
              );
              Navigator.of(tester.element(viewer)).pop();
              await tester.pumpAndSettle();

              final map = find.byType(HouseMap);
              await reveal(map);
              expect(
                calls.where(
                  (r) =>
                      r.url.path == '/v1/house/nearby' &&
                      r.url.queryParameters['feature_id'] == fixture.id(city),
                ),
                isNotEmpty,
              );
              expect(map, findsOneWidget);
              expect(
                tester.widget<HouseMap>(map).nearby.single.house.cityId,
                city,
              );
              expect(tester.takeException(), isNull);
            },
            () => MockClient((r) async {
              calls.add(r);
              final path = r.url.path;
              if (path == '/v1/cities') return fixture.jsonResponse(catalog());
              if (path == '/v1/city/houses')
                return fixture.jsonResponse({
                  'houses': [house(city)],
                  'total': 1,
                });
              if (path == '/v1/feature/${fixture.id(city)}')
                return fixture.jsonResponse(detail());
              if (path == '/v1/feature/${fixture.id(city)}/photo') {
                fail('ordinary card attempted photo mutation');
              }
              if (path == '/v1/house/nearby')
                return fixture.jsonResponse({
                  'house': house(city),
                  'nearby': [
                    {
                      ...house(city, id: '$city-osm-way-43'),
                      'r_name': 'Neighbour $city',
                      'distance_m': 20,
                      'lat': fixture.lat(city) + .0002,
                    },
                    {
                      ...house('msk', id: 'msk-osm-way-44'),
                      'city_id': 'spb',
                      'distance_m': 10,
                    },
                  ],
                });
              if (path.startsWith('/v1/illustration/')) {
                if (r.method == 'GET') return http.Response('', 204);
                expect(r.headers['X-Steria-Intent'], 'explicit-search');
                draws++;
                return http.Response.bytes(Uint8List.fromList(png), 200);
              }
              if (path.startsWith('/v1/photo/') ||
                  r.url.host == 'tile.openstreetmap.org')
                return http.Response.bytes(Uint8List.fromList(png), 200);
              return http.Response('', 404);
            }),
          );
        },
      );
    }
  }
}
