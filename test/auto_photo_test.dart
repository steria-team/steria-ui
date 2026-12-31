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
  test('obsolete ordinary photo mutations fail before network', () async {
    final repo = CityFeatureRepository();
    var calls = 0;
    await http.runWithClient(() async {
      for (final city in ['samui', 'msk', 'bangkok', 'nyc', 'spb']) {
        final id = city == 'nyc' ? 'nyc-oti-42' : fixture.id(city);
        await expectLater(repo.detail(city, id,
            autoPhotoSession: 'owner'), throwsFormatException);
        await expectLater(repo.detail(city, id,
            session: 'owner', photoOnly: true), throwsFormatException);
        await expectLater(repo.detail(city, id,
            session: 'owner', photoOnly: true, yandexPhotoDiscovery: true),
            throwsFormatException);
      }
    }, () => MockClient((r) async {
      calls++;
      return http.Response('', 500);
    }));
    expect(calls, 0);
  });

  for (final city in ['samui', 'msk', 'bangkok']) {
    for (final design in ['glass', 'classic']) {
      for (final session in [null, 'visitor', 'owner']) {
        testWidgets('$city $design $session: stale photo capabilities never start lookup; published photo reads', (tester) async {
          SharedPreferences.setMockInitialValues({
            'appearance.design': design,
            'appearance.animations': false,
            'appearance.themeMode': design == 'glass' ? 'dark' : 'light',
            'location.cities': json.encode(catalog()),
            'location.city': city,
            if (session != null) 'account.session': session,
          });
          final calls = <http.Request>[];
          var published = false;
          final png = base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
          );
          final forbidden = [
            'Найти фото', 'Поиск Яндекса', 'Проверить Commons и найти фото',
            'Найти фото для ИИ', 'Проверить состояние фото',
          ];
          await http.runWithClient(() async {
            await launch(tester, width: design == 'glass' ? 320 : 390,
                loadCities: true);
            await tester.tap(find.text('Parity $city').first);
            await tester.pumpAndSettle();
            expect(find.byKey(headerCat), findsNothing);
            expect(find.byKey(const ValueKey('feature-photo-panel')), findsNothing);
            for (final label in forbidden) {
              expect(find.text(label), findsNothing);
            }
            expect(tester.widget<HousePicture>(find.byType(HousePicture)).house.photo, isNull);
            final loader = find.byType(
              city == 'samui' ? FeatureHouseLoader : MetropolisHouseLoader);
            Navigator.of(tester.element(loader)).pop();
            await tester.pumpAndSettle();

            // Simulate a separately reviewed photo published by an administrator.
            published = true;
            await tester.tap(find.text('Parity $city').first);
            await tester.pumpAndSettle();
            expect(tester.widget<HousePicture>(find.byType(HousePicture)).house.photo, isNotNull);
            expect(find.byKey(headerCat), findsNothing);
            expect(calls.where((r) => r.url.queryParameters.containsKey('auto_photo')), isEmpty);
            expect(calls.where((r) => r.method == 'POST'), isEmpty);
            expect(calls.where((r) => r.url.path == '/v1/feature/${fixture.id(city)}' &&
                r.headers['authorization'] != null), isEmpty);
            expect(tester.takeException(), isNull);
          }, () => MockClient((r) async {
            calls.add(r);
            final path = r.url.path;
            if (path == '/v1/cities') return fixture.jsonResponse(catalog());
            if (path == '/v1/city/houses') return fixture.jsonResponse({
              'houses': [photo.house(city)], 'total': 1,
            });
            if (path == '/v1/feature/${fixture.id(city)}') return fixture.jsonResponse({
              ...fixture.detail(city),
              'house': photo.house(city, photo: published),
              'photo_status': published ? 'ready' : 'not_tried',
              'photo_search_available': true,
              'yandex_photo_search_available': true,
              'auto_photo_available': true,
            });
            if (path.startsWith('/v1/photo/') || r.url.host == 'tile.openstreetmap.org')
              return http.Response.bytes(Uint8List.fromList(png), 200);
            return http.Response('', 404);
          }));
        });
      }
    }
  }
}
