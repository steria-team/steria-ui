import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/widgets/feature_house_loader.dart';
import 'package:steriaf/ui/widgets/metropolis_house_loader.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';

import 'launch.dart';
import 'city_photo_parity_test.dart' as photo;
import 'metropolises_test.dart' as fixture;

Map<String, dynamic> catalog() => {
  'cities': [
    for (final city in photo.catalog()['cities'])
      {...city as Map, if (city['id'] != 'spb') 'auto_photo_enabled': true},
  ],
};
const headerCat = ValueKey('photo-header-research-cat');

void main() {
  test('auto photo credentials cannot authorize explicit paid POST or SPB legacy lookup', () async {
    final repo = CityFeatureRepository();
    await expectLater(
      repo.detail('samui', 'id', session: 'manual', autoPhotoSession: 'auto'),
      throwsFormatException,
    );
    await expectLater(
      repo.detail('spb', 'id', autoPhotoSession: 'auto'),
      throwsFormatException,
    );
  });

  for (final city in ['samui', 'msk', 'bangkok']) {
    for (final design in ['glass', 'classic']) {
      testWidgets(
        '$city $design: actual opening only, cached photo in ordinary picture, no paid POST',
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
          var status = 'not_tried';
          final png = base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
          );
          Iterable<http.Request> auto() =>
              calls.where((r) => r.url.queryParameters['auto_photo'] == '1');
          await http.runWithClient(
            () async {
              await launch(
                tester,
                width: design == 'glass' ? 320 : 390,
                loadCities: true,
              );
              expect(auto(), isEmpty); // feed/preview never initiates lookup
              await tester.tap(find.text('Parity $city').first);
              await tester.pumpAndSettle();
              expect(auto(), hasLength(1));
              expect(auto().single.method, 'GET');
              expect(auto().single.headers['authorization'], 'Bearer owner');
              expect(find.byKey(headerCat), findsOneWidget);
              expect(find.byType(ResearchDesk), findsOneWidget);
              status = 'ready';
              await tester.pump(const Duration(seconds: 3));
              await tester.pumpAndSettle();
              expect(find.byKey(headerCat), findsNothing);
              expect(
                tester
                    .widget<HousePicture>(find.byType(HousePicture))
                    .house
                    .photo,
                isNotNull,
              );
              expect(
                auto(),
                hasLength(1),
              ); // backend status poll is ordinary GET
              final loader = find.byType(
                city == 'samui' ? FeatureHouseLoader : MetropolisHouseLoader,
              );
              Navigator.of(tester.element(loader)).pop();
              await tester.pumpAndSettle();
              // A stale feed card still shows the server's cached result on reopen,
              // without another flagged auto GET during this app session.
              await tester.tap(find.text('Parity $city').first);
              await tester.pumpAndSettle();
              expect(
                tester
                    .widget<HousePicture>(find.byType(HousePicture))
                    .house
                    .photo,
                isNotNull,
              );
              expect(auto(), hasLength(1));
              expect(calls.where((r) => r.method == 'POST'), isEmpty);
              expect(tester.takeException(), isNull);
            },
            () => MockClient((r) async {
              calls.add(r);
              final path = r.url.path;
              if (path == '/v1/cities') return fixture.jsonResponse(catalog());
              if (path == '/v1/city/houses')
                return fixture.jsonResponse({
                  'houses': [photo.house(city)],
                  'total': 1,
                });
              if (path == '/v1/feature/${fixture.id(city)}') {
                if (r.url.queryParameters['auto_photo'] == '1') {
                  expect(status, 'not_tried');
                  status = 'searching';
                }
                return fixture.jsonResponse({
                  ...fixture.detail(city),
                  'house': photo.house(city, photo: status == 'ready'),
                  'photo_status': status,
                  'photo_search_available': status == 'not_tried',
                  'auto_photo_available': status == 'not_tried',
                  if (status == 'searching') 'photo_stage': 'photos',
                });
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

  testWidgets('Guest only reads the shared ready photo; no auto flag or POST', (
    tester,
  ) async {
    const city = 'samui';
    SharedPreferences.setMockInitialValues({
      'appearance.design': 'glass',
      'appearance.animations': false,
      'location.cities': json.encode(catalog()),
      'location.city': city,
    });
    final calls = <http.Request>[];
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );
    await http.runWithClient(
      () async {
        await launch(tester, width: 320, loadCities: true);
        await tester.tap(find.text('Parity $city').first);
        await tester.pumpAndSettle();
        expect(
          tester.widget<HousePicture>(find.byType(HousePicture)).house.photo,
          isNotNull,
        );
        expect(find.byKey(headerCat), findsNothing);
        expect(
          calls.where((r) => r.url.queryParameters.containsKey('auto_photo')),
          isEmpty,
        );
        expect(calls.where((r) => r.method == 'POST'), isEmpty);
      },
      () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == '/v1/cities') return fixture.jsonResponse(catalog());
        if (r.url.path == '/v1/city/houses')
          return fixture.jsonResponse({
            'houses': [photo.house(city)],
            'total': 1,
          });
        if (r.url.path == '/v1/feature/${fixture.id(city)}')
          return fixture.jsonResponse({
            ...fixture.detail(city),
            'house': photo.house(city, photo: true),
            'photo_status': 'ready',
          });
        if (r.url.path.startsWith('/v1/photo/'))
          return http.Response.bytes(png, 200);
        return http.Response('', 404);
      }),
    );
  });

  testWidgets(
    'Auto miss is not retried on reopen; cooldown and explicit control remain',
    (tester) async {
      const city = 'samui';
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'glass',
        'appearance.animations': false,
        'location.cities': json.encode(catalog()),
        'location.city': city,
        'account.session': 'owner',
      });
      final calls = <http.Request>[];
      var status = 'not_tried';
      await http.runWithClient(
        () async {
          await launch(tester, width: 320, loadCities: true);
          await tester.tap(find.text('Parity $city').first);
          await tester.pumpAndSettle();
          expect(find.byKey(headerCat), findsOneWidget);
          status = 'not_found';
          await tester.pump(const Duration(seconds: 3));
          await tester.pumpAndSettle();
          expect(find.byKey(headerCat), findsNothing);
          final loader = find.byType(FeatureHouseLoader);
          Navigator.of(tester.element(loader)).pop();
          await tester.pumpAndSettle();
          await tester.tap(find.text('Parity $city').first);
          await tester.pumpAndSettle();
          final cooldown = find.textContaining('Повторная попытка после');
          await tester.scrollUntilVisible(
            cooldown,
            180,
            scrollable: find.byType(Scrollable).first,
            maxScrolls: 60,
          );
          expect(cooldown, findsOneWidget);
          expect(
            calls.where((r) => r.url.queryParameters['auto_photo'] == '1'),
            hasLength(1),
          );
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
          expect(tester.takeException(), isNull);
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == '/v1/cities')
            return fixture.jsonResponse(catalog());
          if (r.url.path == '/v1/city/houses')
            return fixture.jsonResponse({
              'houses': [photo.house(city)],
              'total': 1,
            });
          if (r.url.path == '/v1/feature/${fixture.id(city)}') {
            if (r.url.queryParameters['auto_photo'] == '1')
              status = 'searching';
            return fixture.jsonResponse({
              ...fixture.detail(city),
              'house': photo.house(city),
              'photo_status': status,
              'photo_search_available': status == 'not_tried',
              if (status == 'searching') 'photo_stage': 'photos',
              if (status == 'not_found')
                'photo_retry_at': '2026-12-30T20:00:00Z',
            });
          }
          return http.Response('', 404);
        }),
      );
    },
  );
}
