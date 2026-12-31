import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/house_picture_switch.dart';

import 'city_photo_parity_test.dart' as parity;
import 'launch.dart';
import 'metropolises_test.dart' as fixture;

final png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// Every city draws like St Petersburg: the licence of the photo does not
/// matter, and neither does the absence of a photo.
Map<String, dynamic> _house(String city, {required bool photo}) {
  final feature = fixture.id(city);
  final image = parity.imageId(city, feature);
  final place = photo ? '' : '&city=$city&feature_id=$feature';
  return {
    ...parity.house(city, photo: photo),
    if (photo)
      'photo': <String, dynamic>{
        ...parity.house(city, photo: true)['photo'] as Map,
        'license': 'CC BY-SA 4.0',
        // An older server still sends these.
        'usage': 'display_only',
        'generation_eligible': false,
      },
    'illustration': '/v1/illustration/$image?v=2$place',
    'illustration_beta': '/v1/illustration/$image/beta?v=1$place',
  };
}

void main() {
  test('drawings need neither a photo nor a licence, only the exact building', () {
    for (final city in ['samui', 'msk', 'bangkok']) {
      for (final photo in [true, false]) {
        final raw = _house(city, photo: photo);
        final data = HouseData.fromJson(raw, cityId: city);
        expect(data.photo != null, photo);
        expect(data.illustration, raw['illustration']);
        expect(data.illustrationBeta, raw['illustration_beta']);
      }
      final image = parity.imageId(city, fixture.id(city));
      for (final wrong in [
        '/v1/illustration/$image?v=2&city=spb&feature_id=${fixture.id(city)}',
        '/v1/illustration/$image?v=2&city=$city&feature_id=$city-osm-way-999',
        '/v1/illustration/$image?v=2&token=1',
        '/v1/illustration/$city-0000000000000000?v=2',
        'https://evil.example/v1/illustration/$image?v=2',
      ]) {
        final data = HouseData.fromJson({
          ..._house(city, photo: false),
          'illustration': wrong,
        }, cityId: city);
        expect(data.illustration, isNull, reason: wrong);
      }
    }
  });

  for (final design in ['glass', 'classic']) {
    for (final photo in [true, false]) {
      testWidgets('$design, ${photo ? 'share-alike' : 'no'} photo: '
          'a drawing starts only from an explicit action', (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'location.city': 'msk',
          'location.cities': json.encode(parity.catalog()),
          'account.session': 'owner',
        });
        final calls = <http.Request>[];
        Iterable<http.Request> posts() =>
            calls.where((r) => r.method == 'POST');
        await http.runWithClient(
          () async {
            await launch(tester, width: 390, loadCities: true);
            await tester.tap(find.text('Parity msk').first);
            await tester.pumpAndSettle();
            expect(posts(), isEmpty);
            if (photo) {
              final view = tester.widget<HousePictureSwitch>(
                find.byType(HousePictureSwitch),
              );
              expect(view.selected, PictureChoice.photo);
              await tester.tap(
                find.byKey(const ValueKey('picture-choice-classic')),
              );
              await tester.pumpAndSettle();
              // Choosing a variant only reads.
              expect(posts(), isEmpty);
              expect(
                calls.any((r) => r.url.path.startsWith('/v1/illustration/')),
                isTrue,
              );
            } else {
              await tester.tap(find.text('Нарисовать').first);
              await tester.pumpAndSettle();
              expect(posts(), isEmpty);
              await tester.tap(find.text('ИИ').last);
              await tester.pump();
              await tester.pump(const Duration(seconds: 1));
              expect(posts(), hasLength(1));
              expect(posts().single.url.queryParameters, {
                'v': '2',
                'city': 'msk',
                'feature_id': fixture.id('msk'),
              });
              expect(
                posts().single.headers['X-Steria-Intent'],
                'explicit-search',
              );
            }
            expect(find.textContaining('недоступен для этой'), findsNothing);
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox());
          },
          () => MockClient((r) async {
            calls.add(r);
            final path = r.url.path;
            if (path == '/v1/cities') {
              return fixture.jsonResponse(parity.catalog());
            }
            if (path == '/v1/city/houses') {
              return fixture.jsonResponse({
                'houses': [_house('msk', photo: photo)],
                'total': 1,
              });
            }
            if (path == '/v1/feature/${fixture.id('msk')}') {
              return fixture.jsonResponse({
                ...fixture.detail('msk'),
                'house': _house('msk', photo: photo),
              });
            }
            if (path.startsWith('/v1/illustration/')) {
              return r.method == 'POST'
                  ? fixture.jsonResponse({
                      'status': 'drawing',
                      'stage': 'queued',
                    }, 202)
                  : http.Response('', 204);
            }
            if (path.startsWith('/v1/photo/') ||
                r.url.host == 'tile.openstreetmap.org') {
              return http.Response.bytes(png, 200);
            }
            return http.Response('', 404);
          }),
        );
      });
    }
  }
}
