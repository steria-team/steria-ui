import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/construction_site.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';

import 'launch.dart';
import 'metropolises_test.dart' as cityFixture;
import 'city_photo_parity_test.dart' as cityPhoto;
import 'building_facts_test.dart' as building;
import 'draw_building.dart';

final png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);
String id(String city) => '$city-osm-way-12345';
String hash(String city) => city == 'spb'
    ? sha256.convert(utf8.encode('Адрес, 1')).toString().substring(0, 16)
    : '$city-${sha256.convert(utf8.encode('$city/${id(city)}')).toString().substring(0, 16)}';
String path(String city) => '/v1/illustration/${hash(city)}/approximate';
String url(String city) =>
    '${path(city)}?v=1${city == 'spb' ? '' : '&city=$city&feature_id=${id(city)}'}';
Map<String, dynamic> fixture(
  String city, {
  bool available = true,
  bool photo = false,
}) => {
  'city_id': city,
  if (city != 'spb') 'feature_id': id(city),
  'r_name': 'Дом',
  'r_adress': 'Адрес, 1',
  'r_style': 'Неоклассицизм',
  'illustration_approximate': url(city),
  'illustration_approximate_available': available,
  if (photo) ...{
    'photo': {
      'url': '/v1/photo/${hash(city)}',
      'page': 'https://commons.wikimedia.org/wiki/File:Test.jpg',
      'author': 'Автор',
      'license': 'CC BY-SA 4.0',
      'usage': 'display_only',
      'generation_eligible': false,
    },
    'illustration': '/v1/illustration/${hash(city)}',
    'illustration_beta': '/v1/illustration/${hash(city)}/beta',
  },
};
Future<void> mount(
  WidgetTester tester,
  HouseData house, {
  bool glass = false,
  bool signed = true,
  double width = 320,
}) async {
  SharedPreferences.setMockInitialValues({
    'appearance.animations': false,
    if (signed) 'account.session': 'session',
  });
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final account = await AccountCubit.load();
  final appearance = await AppearanceCubit.load();
  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider.value(value: account),
        BlocProvider.value(value: appearance),
      ],
      child: MaterialApp(
        theme: ThemeData(extensions: glass ? [GlassColors.dark] : []),
        home: Scaffold(
          body: HousePicture(
            house: house,
            height: 360,
            topInset: 12,
            bottomInset: 12,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  test('all city text-only URLs independent of photo but strictly scoped', () {
    for (final city in ['spb', 'samui', 'msk', 'bangkok']) {
      final parsed = HouseData.fromJson(fixture(city), cityId: city);
      expect(parsed.illustrationApproximate, url(city));
      expect(parsed.illustrationApproximateAvailable, isTrue);
      expect(parsed.photo, isNull);
      expect(parsed.illustration, isNull);
      final cache = HouseData.fromJson(
        fixture(city, available: false),
        cityId: city,
      );
      expect(cache.illustrationApproximate, url(city));
      expect(cache.illustrationApproximateAvailable, isFalse);
      for (final wrong in [
        'https://evil.invalid${url(city)}',
        '/v1/illustration/other/approximate',
        '${url(city)}&x=bad',
      ]) {
        final denied = HouseData.fromJson({
          ...fixture(city),
          'illustration_approximate': wrong,
        }, cityId: city);
        expect(denied.illustrationApproximate, isNull);
        expect(denied.illustrationApproximateAvailable, isFalse);
      }
    }
    final wrong = HouseData.fromJson({
      ...fixture('msk'),
      'illustration_approximate': url('samui'),
    }, cityId: 'msk');
    expect(wrong.illustrationApproximate, isNull);
    final photo = HouseData.fromJson(
      fixture('msk', photo: true),
      cityId: 'msk',
    );
    // Old servers still send the usage of a photo; it no longer matters.
    expect(photo.illustration, '/v1/illustration/${hash('msk')}');
    expect(photo.illustrationBeta, '/v1/illustration/${hash('msk')}/beta');
    expect(photo.illustrationApproximateAvailable, isTrue);
    final saved = MyDrawing.fromJson({
      'house': fixture('msk', photo: true),
      'variant': 'approximate',
      'status': 'ready',
      'at': '2026-12-30T00:00:00Z',
    });
    expect(saved.approximate, isTrue);
    expect(saved.house.illustrationApproximate, url('msk'));
    expect(saved.house.illustration, photo.illustration);
  });
  for (final (city, glass, width) in [
    ('spb', false, 320.0),
    ('samui', true, 390.0),
    ('msk', true, 320.0),
    ('bangkok', false, 900.0),
  ]) {
    testWidgets(
      '$city: approximate explicit start, actual stage, no photo, reopen and prompt',
      (tester) async {
        final house = HouseData.fromJson(fixture(city), cityId: city);
        final requests = <http.Request>[];
        final submit = Completer<http.Response>();
        var started = false, ready = false;
        await http.runWithClient(
          () async {
            await mount(tester, house, glass: glass, width: width);
            await tester.pumpAndSettle();
            expect(requests.map((r) => r.method), ['GET']);
            await pickDrawing(tester, 'approximate');
            await tester.pump();
            expect(find.text('Отправляю запрос…'), findsOneWidget);
            expect(find.byType(ConstructionSite), findsOneWidget);
            expect(requests.where((r) => r.method == 'POST'), hasLength(1));
            submit.complete(
              http.Response('{"status":"drawing","stage":"painting"}', 202),
            );
            await tester.pumpAndSettle();
            expect(find.text('Рисую по описанию'), findsOneWidget);
            await tester.pumpWidget(const SizedBox());
            await tester.pump();
            ready = true;
            await mount(tester, house, glass: glass, width: width);
            await tester.pumpAndSettle();
            expect(
              find.text('ИИ по описанию · примерный вид, не фото'),
              findsOneWidget,
            );
            expect(requests.where((r) => r.method == 'POST'), hasLength(1));
            await tester.tap(find.text('Промпт'));
            await tester.pumpAndSettle();
            expect(
              find.textContaining('не подтверждённый фасад'),
              findsOneWidget,
            );
            expect(find.text('example.org'), findsOneWidget);
            expect(find.text('Стиль: Baroque'), findsOneWidget);
            expect(requests.last.url.path, '${path(city)}/story');
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            requests.add(r);
            expect(
              r.url.path == path(city) || r.url.path == '${path(city)}/story',
              isTrue,
            );
            if (r.url.path.endsWith('/story'))
              return http.Response(
                '{"prompt":"Description","photos":0,"approximate":true,"sources":["https://example.org/fact","javascript:alert(1)"],"source_facts":{"style":{"value":"Baroque","confidence":"ai_found","verified":false,"source":{"url":"https://example.org/fact"}}}}',
                200,
              );
            expect(r.url.queryParameters['city'], city == 'spb' ? null : city);
            if (r.method == 'POST') {
              expect(r.headers['Authorization'], 'Bearer session');
              expect(r.headers['X-Steria-Intent'], 'explicit-search');
              started = true;
              return submit.future;
            }
            return ready
                ? http.Response.bytes(png, 200)
                : started
                ? http.Response('{"status":"drawing","stage":"painting"}', 202)
                : http.Response('', 204);
          }),
        );
      },
    );
  }
  testWidgets(
    'any photo offers every variant, looking at them never starts a drawing',
    (tester) async {
      final house = HouseData.fromJson(
        fixture('msk', photo: true),
        cityId: 'msk',
      );
      final requests = <http.Request>[];
      await http.runWithClient(
        () async {
          await mount(tester, house, glass: true);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('picture-choice-approximate')),
            findsOneWidget,
          );
          await tester.tap(
            find.byKey(const ValueKey('picture-choice-classic')),
            warnIfMissed: false,
          );
          await tester.tap(
            find.byKey(const ValueKey('picture-choice-beta')),
            warnIfMissed: false,
          );
          await tester.pumpAndSettle();
          expect(
            requests
                .where((r) => r.url.path.contains('/illustration/'))
                .map((r) => '${r.method} ${r.url.path}')
                .toSet(),
            {
              'GET /v1/illustration/${hash('msk')}',
              'GET /v1/illustration/${hash('msk')}/beta',
            },
          );
          await tester.tap(
            find.byKey(const ValueKey('picture-choice-approximate')),
          );
          await tester.pumpAndSettle();
          expect(find.text('Создать примерный рисунок'), findsOneWidget);
          expect(requests.where((r) => r.method == 'POST'), isEmpty);
          expect(tester.takeException(), isNull);
        },
        () => MockClient((r) async {
          requests.add(r);
          if (r.url.path.startsWith('/v1/photo/'))
            return http.Response.bytes(png, 200);
          expect(r.url.path, startsWith('/v1/illustration/${hash('msk')}'));
          return http.Response('', 204);
        }),
      );
    },
  );
  testWidgets(
    'unavailable cached URL does not allow a new job; guest never POSTs',
    (tester) async {
      final requests = <http.Request>[];
      await http.runWithClient(
        () async {
          await mount(
            tester,
            HouseData.fromJson(fixture('spb', available: false)),
          );
          await tester.pumpAndSettle();
          expect(drawBuilding, findsNothing);
          expect(
            find.text('Для рисунка пока недостаточно сведений.'),
            findsOneWidget,
          );
          await tester.pumpWidget(const SizedBox());
          await mount(
            tester,
            HouseData.fromJson(fixture('spb')),
            signed: false,
          );
          await tester.pumpAndSettle();
          await pickDrawing(tester, 'approximate');
          await tester.pumpAndSettle();
          expect(requests.where((r) => r.method == 'POST'), isEmpty);
        },
        () => MockClient((r) async {
          requests.add(r);
          return http.Response('', 204);
        }),
      );
    },
  );
  for (final (city, design, width) in [
    ('samui', 'glass', 320.0),
    ('msk', 'classic', 390.0),
    ('bangkok', 'glass', 900.0),
  ]) {
    testWidgets(
      '$city $design: actual city card displays explicit approximation with photo generation disabled',
      (tester) async {
        final feature = cityFixture.id(city);
        final route =
            '/v1/illustration/${cityPhoto.imageId(city, feature)}/approximate';
        final raw = {
          ...cityPhoto.house(city),
          'illustration_approximate':
              '$route?city=$city&feature_id=$feature&v=1',
          'illustration_approximate_available': true,
        };
        final catalog = {
          'cities': [
            for (final entry in cityPhoto.catalog()['cities'])
              {
                ...entry as Map,
                if (entry['id'] == city) 'illustration_enabled': false,
              },
          ],
        };
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'location.city': city,
          'location.cities': json.encode(catalog),
          'account.session': 'session',
        });
        final requests = <http.Request>[];
        await http.runWithClient(
          () async {
            await launch(tester, width: width, loadCities: true);
            await tester.tap(find.text('Parity $city').first);
            await tester.pumpAndSettle();
            expect(drawBuilding, findsOneWidget);
            expect(requests.where((r) => r.method == 'POST'), isEmpty);
            await pickDrawing(tester, 'approximate');
            await tester.pumpAndSettle();
            expect(requests.where((r) => r.method == 'POST'), hasLength(1));
            expect(find.text('Рисую по описанию'), findsOneWidget);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            requests.add(r);
            if (r.url.path == '/v1/cities')
              return cityFixture.jsonResponse(catalog);
            if (r.url.path == '/v1/city/houses')
              return cityFixture.jsonResponse({
                'houses': [raw],
                'total': 1,
              });
            if (r.url.path == '/v1/feature/$feature')
              return cityFixture.jsonResponse({
                ...cityFixture.detail(city),
                'house': raw,
              });
            if (r.url.path == route)
              return r.method == 'POST'
                  ? http.Response(
                      '{"status":"drawing","stage":"painting"}',
                      202,
                    )
                  : http.Response('', 204);
            return http.Response('', 404);
          }),
        );
      },
    );
  }

  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design: exact reviewed Samui pagoda keeps separate source confidence and no-photo explicit drawing',
      (tester) async {
        const city = 'samui';
        const feature = 'samui-osm-way-179791388';
        const name = 'วัดพระเจดีย์แหลมสอ';
        const purpose = 'Буддийская пагода-реликварий';
        const style = 'Архитектура Шривиджая';
        final route =
            '/v1/illustration/${cityPhoto.imageId(city, feature)}/approximate';
        final facts = {
          'name': building.fact(name, 'map_derived'),
          'purpose': {
            ...building.fact(purpose, 'verified'),
            'sources': [
              building.claim(
                purpose,
                'verified',
                url: 'https://culturalenvi.onep.go.th/site/detail/6229',
              ),
              building.claim(
                purpose,
                'verified',
                url: 'https://www.thailandtourismdirectory.go.th/en/attraction/2125',
              ),
            ],
          },
          'style': {
            ...building.fact(style, 'source_reported'),
            'sources': [
              building.claim(
                style,
                'source_reported',
                url: 'https://www.thailandtourismdirectory.go.th/en/attraction/2125',
              ),
            ],
          },
          'years': {'confidence': 'unknown'},
          'architect': {'confidence': 'unknown'},
        };
        final raw = {
          ...cityPhoto.house(city, id: feature),
          'r_name': name,
          'r_adress': '',
          'r_years_string': '',
          'r_architect': '',
          'r_style': style,
          'purpose': {'now': purpose},
          'lat': 9.4,
          'lon': 100.0,
          'building_facts': facts,
          'illustration_approximate':
              '$route?city=$city&feature_id=$feature&v=1',
          'illustration_approximate_available': true,
        };
        final catalog = cityPhoto.catalog();
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'location.city': city,
          'location.cities': json.encode(catalog),
          'account.session': 'session',
        });
        final requests = <http.Request>[];
        await http.runWithClient(
          () async {
            await launch(
              tester,
              width: design == 'glass' ? 320 : 390,
              loadCities: true,
            );
            await tester.tap(find.text(name).first);
            await tester.pumpAndSettle();
            expect(drawBuilding, findsOneWidget);
            final picture = tester.widget<HousePicture>(
              find.byType(HousePicture),
            );
            expect(picture.house.name, name);
            expect(picture.house.purpose?.now, purpose);
            expect(
              picture.house.accuracy('purpose')?.displayConfidence,
              BuildingFactConfidence.verified,
            );
            expect(picture.house.accuracy('purpose')?.sources, hasLength(2));
            expect(
              picture.house.accuracy('style')?.displayConfidence,
              BuildingFactConfidence.sourceReported,
            );
            expect(picture.house.style, style);
            expect(picture.house.year, isEmpty);
            expect(picture.house.architect, isEmpty);
            expect(picture.house.photo, isNull);
            expect(picture.house.illustration, isNull);
            expect(picture.house.illustrationBeta, isNull);
            expect(requests.where((r) => r.method == 'POST'), isEmpty);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            requests.add(r);
            if (r.url.path == '/v1/cities')
              return cityFixture.jsonResponse(catalog);
            if (r.url.path == '/v1/city/houses')
              return cityFixture.jsonResponse({
                'houses': [raw],
                'total': 1,
              });
            if (r.url.path == '/v1/feature/$feature')
              return cityFixture.jsonResponse({
                ...cityFixture.detail(city),
                'id': feature,
                'name': name,
                'address': '',
                'lat': 9.4,
                'lon': 100.0,
                'house': raw,
                'building_facts': facts,
              });
            if (r.url.path == route) return http.Response('', 204);
            return http.Response('', 404);
          }),
        );
      },
    );
  }

  testWidgets('lost POST is uncertain; check status never resubmits', (
    tester,
  ) async {
    final requests = <http.Request>[];
    await http.runWithClient(
      () async {
        await mount(tester, HouseData.fromJson(fixture('spb')));
        await tester.pumpAndSettle();
        await pickDrawing(tester, 'approximate');
        await tester.pumpAndSettle();
        expect(find.text('Рисунок пока недоступен'), findsOneWidget);
        await tester.tap(find.text('Проверить состояние'));
        await tester.pumpAndSettle();
        expect(requests.where((r) => r.method == 'POST'), hasLength(1));
        expect(requests.where((r) => r.method == 'GET'), hasLength(2));
      },
      () => MockClient((r) async {
        requests.add(r);
        if (r.method == 'POST') throw http.ClientException('offline');
        return http.Response('', 204);
      }),
    );
  });

  testWidgets('approximate quota error stops without automatic retry', (
    tester,
  ) async {
    final requests = <http.Request>[];
    await http.runWithClient(
      () async {
        await mount(tester, HouseData.fromJson(fixture('spb')));
        await tester.pumpAndSettle();
        await pickDrawing(tester, 'approximate');
        await tester.pumpAndSettle();
        expect(
          find.text('Ваши рисунки на сегодня закончились'),
          findsOneWidget,
        );
        await tester.pump(const Duration(minutes: 1));
        expect(requests.where((r) => r.method == 'POST'), hasLength(1));
      },
      () => MockClient((r) async {
        requests.add(r);
        return r.method == 'POST'
            ? http.Response('{"limit":"visitor"}', 429)
            : http.Response('', 204);
      }),
    );
  });
  for (final glass in [false, true]) {
    testWidgets('geometry-only cached drawing keeps conditional label in preview, viewer and story ($glass)', (tester) async {
      final calls = <http.Request>[];
      final raw = {
        ...fixture('msk', available: false),
        'illustration_approximate_geometry_only': true,
        'illustration_approximate_geometry': 'compact_outline',
      };
      final house = HouseData.fromJson(raw, cityId: 'msk');
      expect(house.illustrationApproximateGeometryOnly, isTrue);
      expect(house.approximateDrawingLabel, 'Иллюстрация по контуру, внешний вид не подтверждён');
      final legacy = HouseData.fromJson({
        ...fixture('spb'),
        'illustration_approximate_geometry_only': true,
        'illustration_approximate_geometry': 'legacy_catalog',
      });
      expect(legacy.approximateDrawingLabel, 'Условная иллюстрация, фасад неизвестен');
      await http.runWithClient(() async {
        await mount(tester, house, glass: glass, width: 390);
        await tester.pumpAndSettle();
        final label = find.text('Иллюстрация по контуру, внешний вид не подтверждён');
        expect(label, findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('open-drawing-viewer')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(label, findsWidgets);
        Navigator.of(tester.element(label.last)).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Промпт'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Это не фотография: фасад'), findsOneWidget);
        expect(find.text('Основание: компактный контур здания.'), findsOneWidget);
        expect(find.text('Сведения для рисунка'), findsNothing);
        expect(calls.every((r) => r.method == 'GET'), isTrue);
        expect(tester.takeException(), isNull);
      }, () => MockClient((r) async {
        calls.add(r);
        expect(r.method, 'GET');
        if (r.url.path.endsWith('/story')) {
          return cityFixture.jsonResponse({
            'prompt': 'Условный объём', 'unique': '', 'photos': 0,
            'approximate': true, 'geometry_only': true,
            'approximate_geometry': 'compact_outline',
          });
        }
        if (r.url.path == path('msk')) return http.Response.bytes(png, 200);
        return http.Response('', 404);
      }));
    });
  }

}
