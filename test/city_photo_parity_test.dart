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
import 'package:steriaf/ui/widgets/feature_photo_panel.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/ui/widgets/house_map.dart';
import 'package:steriaf/ui/widgets/metropolis_house_loader.dart';
import 'package:steriaf/ui/widgets/feature_house_loader.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';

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
            await tester.ensureVisible(item);
            await tester.tap(item);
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
    testWidgets('$design: unsigned visitor sees photo sign in and never pays', (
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
          final panel = find.byType(FeaturePhotoPanel);
          if (panel.evaluate().isEmpty)
            await tester.scrollUntilVisible(
              panel,
              200,
              scrollable: find.byType(Scrollable).first,
            );
          await tester.ensureVisible(panel);
          await tester.pumpAndSettle();
          expect(
            find.text('Войдите, чтобы искать недостающие сведения.'),
            findsOneWidget,
          );
          expect(find.text('Найти фото'), findsNothing);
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
        '$city $design: explicit photo search and same drawing switch + nearby',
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
          var photoStatus = 'not_tried';
          var posted = 0, draws = 0;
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
          Future<void> reveal(Finder target) async {
            if (target.evaluate().isEmpty) {
              await tester.scrollUntilVisible(
                target,
                200,
                scrollable: find.byType(Scrollable).last,
              );
            }
            await tester.ensureVisible(target.first);
            await tester.pumpAndSettle();
          }

          await http.runWithClient(
            () async {
              await launch(
                tester,
                width: design == 'glass' ? 320 : 390,
                loadCities: true,
              );
              await tester.tap(find.text('Parity $city').first);
              await tester.pumpAndSettle();
              expect(posted, 0);
              final button = find.text('Найти фото');
              await reveal(button);
              await tester.tap(button);
              await tester.pump(const Duration(milliseconds: 50));
              expect(posted, 1);
              expect(find.byType(ResearchDesk), findsOneWidget);
              await tester.pump(const Duration(milliseconds: 500));
              expect(find.text('Ищу лицензированное фото'), findsWidgets);
              // Close in-progress card and reopen: no duplicate POST.
              final loader = find.byType(
                city == 'samui' ? FeatureHouseLoader : MetropolisHouseLoader,
              );
              Navigator.of(tester.element(loader)).pop();
              await tester.pumpAndSettle();
              await tester.tap(find.text('Parity $city').first);
              await tester.pumpAndSettle();
              expect(posted, 1);
              photoStatus = 'ready';
              await tester.pump(const Duration(seconds: 3));
              await tester.pumpAndSettle();
              expect(posted, 1);
              expect(draws, 0);
              final list = find
                  .descendant(of: loader, matching: find.byType(Scrollable))
                  .first;
              tester.state<ScrollableState>(list).position.jumpTo(0);
              await tester.pumpAndSettle();
              final switcher = find.byType(HousePictureSwitch);
              await reveal(switcher);
              expect(switcher, findsOneWidget);
              // Both styles use the same existing viewer and attribution.
              expect(
                find.descendant(of: switcher, matching: find.text('ИИ Бета')),
                findsOneWidget,
              );
              await tester.tap(
                find.descendant(of: switcher, matching: find.text('ИИ Бета')),
              );
              await tester.pumpAndSettle();
              expect(draws, 0);
              final create = find.byKey(
                const ValueKey('explicit-drawing-start'),
              );
              if (create.hitTestable().evaluate().isEmpty) await reveal(create);
              await tester.tap(create);
              await tester.pumpAndSettle();
              expect(draws, 1);
              // The new separate action may be lower in the header. Return
              // to the image before testing the viewer's actual tap.
              tester.state<ScrollableState>(list).position.jumpTo(0);
              await tester.pumpAndSettle();
              final photoCredit = find.textContaining(
                'Фото карточки: Fixture author',
              );
              expect(photoCredit, findsOneWidget);
              final open = find.byKey(const ValueKey('open-drawing-viewer'));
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

              expect(
                calls.where(
                  (r) =>
                      r.url.path == '/v1/house/nearby' &&
                      r.url.queryParameters['feature_id'] == fixture.id(city),
                ),
                isNotEmpty,
              );
              final map = find.byType(HouseMap);
              await reveal(map);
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
                expect(r.method, 'POST');
                expect(r.headers['authorization'], 'Bearer owner');
                posted++;
                photoStatus = 'searching';
                return fixture.jsonResponse(detail(), 202);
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
