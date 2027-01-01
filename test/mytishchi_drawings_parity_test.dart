import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart' show BuiltInMapCachingProvider;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/api/owner_http.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';

import 'city_photo_parity_test.dart' as media;
import 'draw_building.dart';
import 'launch.dart';
import 'metropolises_test.dart' as fixture;
import 'owner_access_gate_test.dart' as gate;
import 'unified_building_research_test.dart' as research;

const _city = 'msk';
const _feature = 'msk-osm-way-42';
const _title = 'Дом в Мытищах';
const _address = 'Мытищи, улица Борисовка, 28';
const _session = 'mytishchi-test';
const _kinds = ['classic', 'beta', 'approximate'];
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

String _path(String kind) =>
    '/v1/illustration/${media.imageId(_city, _feature)}'
    '${kind == 'classic' ? '' : '/$kind'}';

Map<String, dynamic> _house() => {
  'city_id': _city,
  'feature_id': _feature,
  'district_id': 'mytishchi',
  'r_name': _title,
  'r_adress': _address,
  'lat': 55.91,
  'lon': 37.72,
  // An exact building can search for its drawing's photo itself. A card
  // does not need a published photo or an enabled standalone photo search.
  for (final kind in _kinds)
    (kind == 'classic' ? 'illustration' : 'illustration_$kind'):
        '${_path(kind)}?city=$_city&feature_id=$_feature&v=1',
  'illustration_approximate_available': true,
  'building_facts': {
    'name': fixture.fact(_title),
    'address': fixture.fact(_address),
    'floors': fixture.fact('25'),
  },
};

void _preferences(WidgetTester tester, String design) {
  // The full card includes the ordinary nearby map. Keep its widget-test
  // cache local/read-only instead of invoking an unavailable native plugin.
  BuiltInMapCachingProvider.getOrCreateInstance(
    cacheDirectory: '.dart_tool/mytishchi_drawing_tiles', readOnly: true,
  );
  SharedPreferences.setMockInitialValues({
    'appearance.design': design,
    'appearance.animations': false,
    'appearance.themeMode': design == 'glass' ? 'dark' : 'light',
    'location.city': _city,
    'location.cities': json.encode(research.catalog()),
    'account.session': _session,
  });
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

http.Response _read(http.Request request) {
  final path = request.url.path;
  if (path == '/v1/cities') return fixture.jsonResponse(research.catalog());
  if (path == '/v1/city/houses') {
    return fixture.jsonResponse({
      'houses': [_house()],
      'total': 1,
    });
  }
  if (path == '/v1/feature/$_feature') {
    return fixture.jsonResponse({
      'city': _city,
      'id': _feature,
      'district_id': 'mytishchi',
      'name': _title,
      'address': _address,
      'status': 'partial',
      'house': _house(),
      'building_facts': _house()['building_facts'],
      'photo_search_available': false,
      'photo_search_reason': 'unsupported_locality',
    });
  }
  if (path == '/v1/building-research/$_feature') {
    return fixture.jsonResponse({
      ...research.answer(_city, _feature, 'partial', available: true),
      'building_facts': _house()['building_facts'],
      'entry_available': false,
      'entry_reason': 'photo_lookup_failed',
      'free_status': 'unsupported',
      'free_search_available': false,
      'auto_status': 'not_tried',
      'auto_image_status': 'ineligible',
      'missing_fields': ['years', 'style', 'architect', 'purpose'],
      'filtered_fields': [],
    });
  }
  return http.Response('', 404);
}

Future<void> _openCard(WidgetTester tester) async {
  await tester.tap(find.text(_title).first);
  await tester.pumpAndSettle();
  final picture = tester.widget<HousePicture>(find.byType(HousePicture).first);
  expect(picture.house.isMytishchi, isTrue);
  expect(picture.house.featureId, _feature);
  expect(picture.house.photo, isNull);
  expect(find.text('Рисунки для Мытищ пока недоступны.'), findsNothing);
}

Future<void> _closeCard(WidgetTester tester) async {
  Navigator.of(tester.element(find.byType(HousePicture).first)).pop();
  await tester.pumpAndSettle();
}

Future<void> _openKinds(WidgetTester tester) async {
  final opener = drawBuilding.evaluate().isNotEmpty
      ? drawBuilding
      : find.byKey(const ValueKey('picture-choice-more'));
  expect(opener, findsOneWidget);
  await tester.ensureVisible(opener);
  await tester.pumpAndSettle();
  await tester.tap(opener);
  await tester.pumpAndSettle();
}

Future<void> _closeKinds(WidgetTester tester, String kind) async {
  Navigator.of(tester.element(find.byKey(ValueKey('draw-$kind')))).pop();
  await tester.pumpAndSettle();
}

Future<void> _decodeDrawings(WidgetTester tester) async {
  await tester.runAsync(() async {
    await precacheImage(
      MemoryImage(_png),
      tester.element(find.byType(HousePicture).first),
    );
  });
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() {
    OwnerAccessTransport.active?.revoke();
    OwnerAccessTransport.active = null;
  });

  for (final design in ['glass', 'classic']) {
    for (final kind in _kinds) {
      testWidgets(
        '$design Mytishchi $kind: explicit start, lost reply and reopen stay single-flight',
        (tester) async {
          _preferences(tester, design);
          final calls = <http.Request>[];
          var ready = false;
          await http.runWithClient(
            () async {
              await launch(
                tester,
                width: design == 'glass' ? 320 : 390,
                loadCities: true,
              );
              await _openCard(tester);
              expect(calls.where((r) => r.method != 'GET'), isEmpty);
              expect(
                calls
                    .where((r) => r.url.path.contains('/illustration/'))
                    .map((r) => r.url.path)
                    .toSet(),
                _kinds.map(_path).toSet(),
              );
              await _openKinds(tester);
              for (final option in _kinds) {
                expect(find.byKey(ValueKey('draw-$option')), findsOneWidget);
              }
              await _closeKinds(tester, kind);
              expect(calls.where((r) => r.method != 'GET'), isEmpty);

              await pickDrawing(tester, kind);
              await tester.pumpAndSettle();
              final start = calls.where((r) => r.method == 'POST').single;
              expect(start.url.path, _path(kind));
              expect(start.url.queryParameters['city'], _city);
              expect(start.url.queryParameters['feature_id'], _feature);
              expect(start.headers['Authorization'], 'Bearer $_session');
              expect(start.headers['X-Steria-Intent'], 'explicit-search');

              // The same AccountCubit survives real route close/reopen. A GET
              // 204 after a lost POST reply cannot release the unknown attempt.
              await _closeCard(tester);
              final beforeReopen = calls.length;
              await _openCard(tester);
              expect(
                calls.skip(beforeReopen).every((r) => r.method == 'GET'),
                isTrue,
              );
              expect(
                calls.skip(beforeReopen).any((r) => r.url.path == _path(kind)),
                isTrue,
              );
              await _openKinds(tester);
              for (final claimed
                  in kind == 'approximate' ? [kind] : ['classic', 'beta']) {
                expect(find.byKey(ValueKey('draw-$claimed')), findsNothing);
              }
              await _closeKinds(
                tester,
                kind == 'approximate' ? 'classic' : 'approximate',
              );
              await tester.pump(const Duration(seconds: 15));
              await tester.pumpAndSettle();
              expect(calls.where((r) => r.method == 'POST'), hasLength(1));

              // A later opening recovers already saved media through GET only.
              await _closeCard(tester);
              ready = true;
              await _openCard(tester);
              await _decodeDrawings(tester);
              for (final variant in _kinds) {
                expect(
                  find.byKey(ValueKey('picture-choice-$variant')),
                  findsOneWidget,
                );
              }
              expect(calls.where((r) => r.method == 'POST'), hasLength(1));
              expect(
                calls
                    .where((r) => r.method == 'GET')
                    .every((r) => r.headers['X-Steria-Intent'] == null),
                isTrue,
              );
              expect(tester.takeException(), isNull);
              await tester.pumpWidget(const SizedBox.shrink());
              await tester.pumpAndSettle();
            },
            () => MockClient((request) async {
              calls.add(request);
              if (_kinds.map(_path).contains(request.url.path)) {
                expect(request.url.queryParameters['city'], _city);
                expect(request.url.queryParameters['feature_id'], _feature);
                if (request.method == 'POST')
                  throw http.ClientException('lost start reply');
                return ready
                    ? http.Response.bytes(_png, 200)
                    : http.Response('', 204);
              }
              expect(request.method, 'GET');
              return _read(request);
            }),
          );
        },
      );
    }

    for (final status in [200, 404, 202]) {
      testWidgets(
        '$design Mytishchi guest: media $status is read-only despite owner capability flags',
        (tester) async {
          _preferences(tester, design);
          final calls = <http.Request>[];
          await http.runWithClient(
            () async {
              final (account, policy) = await gate.mount(
                tester,
                address: gate.exact,
                design: design,
                width: design == 'glass' ? 320 : 390,
              );
              await tester.pumpAndSettle();
              expect(policy.isGuest, isTrue);
              expect(policy.isOpen, isFalse);
              final picture = tester.widget<HousePicture>(
                find.byType(HousePicture).first,
              );
              expect(picture.house.isMytishchi, isTrue);
              if (status == 200) {
                await _decodeDrawings(tester);
                for (final (kind, caption) in [
                  ('classic', 'Создано ИИ · примерный вид'),
                  ('beta', 'Создано ИИ Бета · примерный вид'),
                  ('approximate', 'ИИ по описанию · примерный вид, не фото'),
                ]) {
                  final choice = find.byKey(ValueKey('picture-choice-$kind'));
                  await Scrollable.ensureVisible(tester.element(choice), alignment: .45);
                  await tester.pumpAndSettle();
                  expect(choice.hitTestable(), findsOneWidget);
                  await tester.tap(choice.hitTestable());
                  await tester.pumpAndSettle();
                  expect(find.text(caption), findsOneWidget);
                }
              }
              for (final key in [
                'draw-building',
                'explicit-drawing-start',
                'unified-research-start',
              ]) {
                expect(find.byKey(ValueKey(key)), findsNothing);
              }
              expect(find.text('Промпт'), findsNothing);
              expect(find.text('Проверить состояние'), findsNothing);
              final mediaReads = calls
                  .where((r) => r.url.path.contains('/illustration/'))
                  .length;
              expect(mediaReads, 3);
              await tester.pump(const Duration(seconds: 15));
              await tester.pumpAndSettle();
              expect(
                calls.where((r) => r.url.path.contains('/illustration/')),
                hasLength(mediaReads),
              );
              expect(calls.every((r) => r.method == 'GET'), isTrue);
              expect(
                calls
                    .where((r) => r.url.path.contains('/illustration/'))
                    .every(
                      (r) =>
                          r.headers['Authorization'] == 'Bearer $_session' &&
                          r.url.queryParameters['city'] == _city &&
                          r.url.queryParameters['feature_id'] == _feature &&
                          r.headers['X-Steria-Intent'] == null,
                    ),
                isTrue,
              );
              expect(tester.takeException(), isNull);
              await tester.pumpWidget(const SizedBox.shrink());
              await tester.pumpAndSettle();
              await account.close();
            },
            () => MockClient((request) async {
              calls.add(request);
              if (request.url.path == '/v1/auth') {
                return fixture.jsonResponse({
                  'providers': ['yandex'],
                  'guest_read_only': true,
                });
              }
              if (request.url.path == '/v1/auth/owner')
                return http.Response('{}', 403);
              if (_kinds.map(_path).contains(request.url.path)) {
                return status == 200
                    ? http.Response.bytes(_png, 200)
                    : http.Response(
                        '{"status":"drawing","stage":"painting"}',
                        status,
                      );
              }
              if (request.url.path == '/v1/building-research/$_feature') {
                return fixture.jsonResponse({
                  ...json.decode(_read(request).body) as Map<String, dynamic>,
                  'entry_available': true,
                  'free_search_available': true,
                  'auto_status': 'running',
                  'auto_image_status': 'reserved',
                  'quota': {'owner': true},
                });
              }
              return _read(request);
            }),
          );
        },
      );
    }
  }
}
