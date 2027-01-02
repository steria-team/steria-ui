// Local browser fixture for the actual production shell and navigation.
//
// flutter build web --release --no-web-resources-cdn --no-wasm-dry-run \
//   --dart-define=STERIA_API_URL=https://steria-fixture.invalid \
//   --target=tool/perf/tab_motion_browser.dart --output=build/tab-motion-qa
// python3 -m http.server 8872 --bind 127.0.0.1 --directory build/tab-motion-qa
// Open /?design=glass&theme=light&motion=on (also classic/dark/off).
// Add &home=on to exercise the opt-in map home with a local catalogue.
// Build with STERIA_QA_RELEASE=true and open / without query parameters to
// check the update announcement (production defers it during query flows).
// All http.Client requests, including map tiles, terminate in MockClient;
// no application request is forwarded. CanvasKit and bundled assets are local.
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/app_version.dart';
import 'package:steriaf/bloc/house/house_repository.dart';
import 'package:steriaf/main.dart' as production;

const _fixtureHost = 'steria-fixture.invalid';
const _ownerSession = 'tab-motion-fixture-owner';
const _city = <String, Object>{
  'id': 'spb',
  'name': 'Санкт-Петербург',
  'lat': 59.9343,
  'lon': 30.3351,
  'zoom': 16,
  'bounds': <double>[29.4, 59.55, 31.0, 60.25],
  'footprints': true,
  'building_count': 3,
  'research_enabled': false,
  'building_research_enabled': false,
  'illustration_enabled': false,
  'photo_search_enabled': false,
  'auto_photo_enabled': false,
  'purpose_search_enabled': false,
};

bool get _home => Uri.base.queryParameters['home'] == 'on';

List<Map<String, Object>> get _cities => [
  {..._city, if (_home) 'building_research_enabled': true},
  if (_home)
    for (final city in const {
      'msk': 'Москва',
      'bangkok': 'Бангкок',
      'samui': 'Самуи',
    }.entries)
      {..._city, 'id': city.key, 'name': city.value},
];

Future<void> main() async {
  // A hard runtime check also applies to release builds, where asserts vanish.
  if (HouseRepository.baseUrl != 'https://$_fixtureHost') {
    throw StateError(
      'Build this fixture with STERIA_API_URL=https://$_fixtureHost',
    );
  }
  await http.runWithClient(() async {
    WidgetsFlutterBinding.ensureInitialized();
    // Keep real Flutter semantics available for CUA throughout this fixture.
    WidgetsBinding.instance.ensureSemantics();
    final options = Uri.base.queryParameters;
    // This browser test fixture must never read or persist real local sessions.
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({
      'appearance.design': options['design'] == 'classic' ? 'classic' : 'glass',
      'appearance.themeMode': options['theme'] == 'dark' ? 'dark' : 'light',
      'appearance.animations': options['motion'] != 'off',
      'appearance.mapHome': _home,
      'appearance.mapStyle': 'osm',
      'account.session': _ownerSession,
      'account.provider': 'yandex',
      'onboarding.seen': true,
      'release.seenVersion': const bool.fromEnvironment('STERIA_QA_RELEASE')
          ? '7.18.0'
          : appVersion,
      'location.city': 'spb',
      'location.cities': jsonEncode({'cities': _cities}),
    });
    await production.main();
  }, () => MockClient(_reply));
}

http.Response _json(Object value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<http.Response> _reply(http.Request request) async {
  final uri = request.url;
  if (request.method != 'GET' && request.method != 'HEAD') {
    debugPrint('TAB_MOTION_QA BLOCKED ${request.method} ${uri.path}');
    throw StateError('Mutations are not allowed in navigation QA');
  }
  if (uri.host == 'tile.openstreetmap.org') {
    return http.Response.bytes(
      base64Decode(_tile),
      200,
      headers: {'content-type': 'image/png'},
    );
  }
  if (uri.host != _fixtureHost && uri.origin != Uri.base.origin) {
    debugPrint('TAB_MOTION_QA BLOCKED HOST ${uri.host}');
    throw StateError('Unexpected fixture host');
  }
  debugPrint('TAB_MOTION_QA ${request.method} ${uri.path}');
  switch (uri.path) {
    case '/v1/auth':
      return _json({
        'providers': ['yandex'],
      });
    case '/v1/auth/owner':
      return _json({
        'owner': request.headers['authorization'] == 'Bearer $_ownerSession',
      });
    case '/v1/cities':
      return _json({'cities': _cities});
    case '/v1/suggest':
      return _json({
        'suggestions': [
          {
            'city_id': 'spb',
            'feature_id': 'spb-osm-way-910001',
            'type': 'house',
            'title': 'Тестовое здание 1',
            'subtitle': 'Локальная схема, 1',
            'query': 'Локальная схема, 1',
          },
        ],
      });
    case '/v1/house':
      return _json({
        'r_name': 'Тестовое здание 1',
        'r_adress': 'Локальная схема, 1',
        'lat': 59.93425,
        'lon': 30.3334,
      });
    case '/v1/feature/spb-osm-way-910001':
      return _json({
        'city': 'spb',
        'id': 'spb-osm-way-910001',
        'name': 'Тестовое здание 1',
        'address': 'Локальная схема, 1',
        'lat': 59.93425,
        'lon': 30.3334,
        'sources': [],
      });
    case '/v1/city/houses':
      return _json({'houses': [], 'total': 0});
    case '/v1/map/features':
      return _json({
        'type': 'FeatureCollection',
        'truncated': false,
        'features': [
          for (var i = 0; i < 3; i++)
            {
              'type': 'Feature',
              'id': 'spb-osm-way-${910001 + i}',
              'properties': {
                'name': 'Тестовое здание ${i + 1}',
                'address': 'Локальная схема, ${i + 1}',
                'source': 'fixture',
                'has_meaningful_info': i == 0,
              },
              'geometry': {
                'type': 'Polygon',
                'coordinates': [
                  [
                    [30.333 + i * .002, 59.934],
                    [30.3338 + i * .002, 59.934],
                    [30.3338 + i * .002, 59.9345],
                    [30.333 + i * .002, 59.9345],
                    [30.333 + i * .002, 59.934],
                  ],
                ],
              },
            },
        ],
      });
    case '/v1/version':
      return _json({
        'version': 'local-fixture',
        'updated_at': '2027-01-01T00:00:00Z',
      });
    case '/v1/illustrations/stats':
      return _json({
        'drawn': 0,
        'failed': 0,
        'drawn_today': 0,
        'left_today': 0,
        'per_day': 0,
      });
    case '/v1/research/quota':
      return _json({'remaining': 0, 'global_remaining': 0});
    case '/version.json':
      return _json({
        'version': appVersion,
        'build_time': '2020-01-01T00:00:00Z',
      });
    default:
      return _json({}, 404);
  }
}

// Existing synthetic city-sheet fixture tile; no downloaded or private media.
const _tile =
    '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';
