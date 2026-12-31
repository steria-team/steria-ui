import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/widgets/feature_house_loader.dart';
import 'package:steriaf/ui/widgets/metropolis_house_loader.dart';

import 'auto_photo_test.dart' as auto;
import 'city_photo_parity_test.dart' as photo;
import 'metropolises_test.dart' as fixture;
import 'launch.dart';

void main() {
  test('closed photo diagnostic schema and older response', () {
    const unknown = 'secret-token-raw-payload';
    final old = FeatureDetail({'photo_search_available': true});
    expect(old.photoFailure, isNull);
    expect(old.photoSearchAvailable, true);
    final newer = FeatureDetail({
      'city': 'msk',
      'photo_reason': 'commons_backoff',
      'photo_search_available': true,
      'auto_photo_available': true,
      'yandex_photo_search_available': true,
      'photo_failure_code': unknown,
      'photo_failure_status': 999,
      'photo_failure_api_code': unknown,
      'photo_failure_operation': unknown,
      'photo_failure_detail': unknown,
      'photo_attempt_origin': unknown,
      'photo_attempt_count': 1000001,
      'photo_failure_retry_at': unknown,
    });
    expect(newer.photoSearchAvailable, false);
    expect(newer.autoPhotoAvailable, false);
    expect(newer.yandexPhotoSearchAvailable, false);
    final failure = newer.photoFailure!;
    expect(failure.category, 'photo_search_other');
    expect(failure.httpStatus, isNull);
    expect(failure.apiCode, isNull);
    expect(failure.operation, isNull);
    expect(failure.detail, isNull);
    expect(failure.origin, isNull);
    expect(failure.attemptCount, isNull);
    expect(failure.retryAt, isNull);
  });

  for (final city in ['msk', 'bangkok', 'samui']) {
    for (final design in ['glass', 'classic']) {
      testWidgets(
        '$city $design: Commons pause or stale manual capability cannot create ordinary mutation',
        (tester) async {
          SharedPreferences.setMockInitialValues({
            'appearance.design': design,
            'appearance.animations': false,
            'appearance.themeMode': design == 'glass' ? 'dark' : 'light',
            'location.cities': json.encode(auto.catalog()),
            'location.city': city,
            'account.session': 'owner',
          });
          final calls = <http.Request>[];
          var state = 'commons_backoff';
          var posts = 0;
          Map<String, dynamic> detail() => {
            ...fixture.detail(city),
            'house': photo.house(city),
            'photo_status': 'failed',
            'photo_reason': state,
            'photo_search_available': state == 'commons_manual_probe_required',
            'auto_photo_available': false,
            'yandex_photo_search_available': false,
            if (state == 'commons_backoff')
              'photo_retry_at': '2026-12-31T01:00:00Z',
            'photo_failure_code': 'commons_maxlag',
            'photo_failure_status': 200,
            'photo_failure_api_code': 'maxlag',
            'photo_failure_operation': 'geosearch',
            'photo_failure_detail': 'api_code',
            'photo_attempt_origin': 'manual',
            'photo_attempt_count': 1,
            'photo_failure_at': '2026-12-30T10:00:00Z',
            'photo_failure_retry_at': '2026-12-30T14:00:00Z',
            'raw': 'secret-provider-token',
          };
          await http.runWithClient(
            () async {
              await launch(
                tester,
                width: design == 'glass' ? 320 : 390,
                loadCities: true,
              );
              await tester.tap(find.text('Parity $city').first);
              await tester.pumpAndSettle();
              expect(find.byKey(const ValueKey('feature-photo-panel')), findsNothing);
              expect(find.text('Найти фото'), findsNothing);
              expect(find.text('Поиск Яндекса'), findsNothing);
              expect(find.text('Проверить Commons и найти фото'), findsNothing);
              expect(find.textContaining('secret-provider-token'), findsNothing);
              expect(posts, 0);
              state = 'commons_manual_probe_required';
              final loader = find.byType(
                city == 'samui' ? FeatureHouseLoader : MetropolisHouseLoader,
              );
              Navigator.of(tester.element(loader)).pop();
              await tester.pumpAndSettle();
              await tester.tap(find.text('Parity $city').first);
              await tester.pumpAndSettle();
              expect(posts, 0);
              expect(find.text('Проверить Commons и найти фото'), findsNothing);
              expect(calls.where((r) => r.url.queryParameters.containsKey('auto_photo')), isEmpty);
              expect(
                calls
                    .where((r) => r.method == 'POST')
                    .every(
                      (r) => !r.url.queryParameters.containsKey('discovery'),
                    ),
                true,
              );
              expect(tester.takeException(), isNull);
            },
            () => MockClient((r) async {
              calls.add(r);
              final path = r.url.path;
              if (path == '/v1/cities')
                return fixture.jsonResponse(auto.catalog());
              if (path == '/v1/city/houses')
                return fixture.jsonResponse({
                  'houses': [photo.house(city)],
                  'total': 1,
                });
              if (path == '/v1/feature/${fixture.id(city)}')
                return fixture.jsonResponse(detail());
              if (path == '/v1/feature/${fixture.id(city)}/photo') {
                expect(r.method, 'POST');
                posts++;
                state = 'commons_backoff';
                return fixture.jsonResponse(detail(), 429);
              }
              return http.Response('', 404);
            }),
          );
        },
      );
    }
  }
}
