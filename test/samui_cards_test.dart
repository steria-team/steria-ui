import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/map/osm_evidence.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/glass/glass_house_morph.dart';
import 'package:steriaf/ui/widgets/feature_house_loader.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';
import 'package:steriaf/ui/widgets/sheet_fact_group.dart';
import 'package:steriaf/ui/widgets/house_image.dart';

import 'launch.dart';
import 'building_detail_navigation.dart';
import 'settings_navigation.dart';

const _city = {
  'id': 'samui',
  'name': 'Самуи',
  'lat': 9.512,
  'lon': 100.005,
  'zoom': 12,
  'bounds': [99.89, 9.4, 100.13, 9.62],
  'footprints': true,
};
const _id = 'samui-osm-way-1144600396';
const _drawing = 'samui-b324890d2f0a0299';
final _catalog = {
  'cities': [City.spb.toJson(), _city],
};
const _source = {
  'url': 'https://example.org/fixture',
  'title': 'Проверенный источник',
};
const _photo = {
  'url': '/v1/photo/$_drawing',
  'page': 'https://commons.wikimedia.org/wiki/File:Fixture.jpg',
  'author': 'Fixture photographer',
  'license': 'CC BY-SA 4.0',
};
Map<String, dynamic> _house({
  bool image = false,
  String id = _id,
  String name = 'Fixture Research Hotel',
}) => {
  'city_id': 'samui',
  'feature_id': id,
  'r_name': name,
  'r_adress': 'Fixture address',
  'r_years_string': '1950',
  'r_architect': 'Fixture architect',
  'r_style': 'Fixture style',
  'purpose': {
    'now': 'Гостиница',
    'ai': true,
    'sources': ['https://example.org/fixture'],
  },
  'lat': 9.46582,
  'lon': 100.04539,
  if (image) ...{
    'photo': _photo,
    'illustration': '/v1/illustration/$_drawing?v=2',
    'illustration_beta': '/v1/illustration/$_drawing/beta?v=1',
  },
};
Map<String, dynamic> _detail({String status = 'partial', bool image = false}) =>
    {
      'id': _id,
      'city': 'samui',
      'status': status,
      'name': 'Fixture Research Hotel',
      'address': 'Fixture address',
      'lat': 9.46582,
      'lon': 100.04539,
      'photo_status': image
          ? 'ready'
          : status == 'researching'
          ? 'searching'
          : 'not_tried',
      if (status == 'researching') 'stage': 'photos',
      'house': _house(image: image),
      'sources': [_source],
      'info': {
        'purpose': {'value': 'Гостиница', 'source': _source},
        'years': {'value': '1950', 'source': _source},
      },
    };
http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(json.encode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test(
    'a verified backend years fact fills a Samui card without a house envelope',
    () {
      final seed = HouseData.fromJson(
        _house()..remove('r_years_string'),
        cityId: 'samui',
      );
      final payload = _detail()..remove('house');
      expect(FeatureDetail(payload).displayHouse(seed).year, '1950');
      payload['info'] = {
        'years': {'value': '1850'},
      };
      expect(FeatureDetail(payload).displayHouse(seed).year, isEmpty);
    },
  );

  test('Samui accepts only a proxied photo with a named licence and matching drawing IDs', () {
    final verified = HouseData.fromJson(_house(image: true), cityId: 'samui');
    expect(verified.photo?.credit, contains('CC BY-SA'));
    expect(houseMorphIdentity(verified), 'samui:feature:$_id');
    expect(verified.illustration, '/v1/illustration/$_drawing?v=2');
    expect(verified.illustrationBeta, '/v1/illustration/$_drawing/beta?v=1');
    expect(verified.purposeUrl, isNull);
    final wrong = HouseData.fromJson({
      ..._house(image: true),
      'illustration': '/v1/illustration/spb-id',
      'illustration_beta': 'https://evil.invalid/x',
    }, cityId: 'samui');
    expect(wrong.illustration, isNull);
    expect(wrong.illustrationBeta, isNull);
    final unlicensed = HouseData.fromJson({
      ..._house(image: true),
      'photo': {..._photo, 'license': ''},
    }, cityId: 'samui');
    expect(unlicensed.photo, isNull);
    expect(houseMorphIdentity(unlicensed), isNull);
    // The drawings do not depend on the photo or its licence.
    expect(unlicensed.illustration, verified.illustration);
    expect(unlicensed.illustrationBeta, verified.illustrationBeta);
    expect(verified.signInTarget, 'steria-feature://samui/$_id');
  });
  test('City feed accepts only same-city IDs and forward pagination', () async {
    await http.runWithClient(
      () async {
        final page = await CityFeatureRepository().houses('samui', offset: 20);
        expect(page.houses.map((h) => h.featureId), [_id]);
        expect(page.nextOffset, 40);
        expect(page.total, 41);
      },
      () => MockClient((r) async {
        expect(r.url.queryParameters, {
          'city': 'samui',
          'offset': '20',
          'limit': '20',
        });
        return _json({
          'houses': [
            _house(),
            {..._house(), 'city_id': 'spb'},
            {..._house(), 'feature_id': ''},
          ],
          'total': 41,
          'next_offset': 40,
        });
      }),
    );
  });

  testWidgets(
    'Feed pagination and failed refresh keep verified data, not examples',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'location.cities': json.encode(_catalog),
        'location.city': 'samui',
        'appearance.animations': false,
      });
      var failingOffset = 20;
      final offsets = <int>[];
      final requests = <http.Request>[];
      await http.runWithClient(
        () async {
          await launch(tester, width: 600, loadCities: true);
          expect(find.text('Fixture Research Hotel'), findsOneWidget);
          final more = find.byKey(const ValueKey('samui-more'));
          await tester.scrollUntilVisible(
            more,
            180,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.tap(more);
          await tester.pumpAndSettle();
          expect(offsets, [0, 20]);
          final retry = find.text('Повторить');
          await tester.ensureVisible(retry);
          failingOffset = -1;
          await tester.tap(retry);
          await tester.pumpAndSettle();
          expect(offsets, [0, 20, 20]);
          expect(find.text('Fixture Research Hotel'), findsOneWidget);
          expect(find.text('Second fixture'), findsOneWidget);
          failingOffset = 0;
          final city = tester
              .element(find.text('Second fixture'))
              .read<CityCubit>();
          // Two actual notifications in the same turn (photo and fact commit)
          // must share one refresh, and a repeated revision is ignored.
          city.notifyFeedChanged();
          city.notifyCommittedBuildingFacts('samui', 'samui-osm-way-2', 'r1');
          city.notifyCommittedBuildingFacts('samui', 'samui-osm-way-2', 'r1');
          await tester.pumpAndSettle();
          final error = find.text(
            'Не удалось обновить базу. Показаны сохранённые сведения.',
          );
          await tester.scrollUntilVisible(
            error,
            180,
            scrollable: find.byType(Scrollable).last,
          );
          expect(error, findsOneWidget);
          expect(find.text('Примеры объектов на карте'), findsNothing);
          await Scrollable.ensureVisible(tester.element(retry), alignment: 0.5);
          await tester.pumpAndSettle();
          expect(retry.hitTestable(), findsOneWidget);
          failingOffset = -1;
          await tester.tap(retry);
          await tester.pumpAndSettle();
          expect(offsets, [0, 20, 20, 0, 0, 20]);
          expect(find.text('Fixture Research Hotel'), findsOneWidget);
          expect(find.text('Second fixture'), findsOneWidget);
          expect(requests.where((r) => r.method != 'GET'), isEmpty);
        },
        () => MockClient((r) async {
          requests.add(r);
          if (r.url.path == '/v1/cities') return _json(_catalog);
          if (r.url.path == '/v1/city/houses') {
            final offset = int.parse(r.url.queryParameters['offset']!);
            offsets.add(offset);
            if (offset == failingOffset) return http.Response('', 503);
            if (offset == 20)
              return _json({
                'houses': [
                  _house(id: 'samui-osm-way-2', name: 'Second fixture'),
                ],
                'total': 2,
              });
            return _json({
              'houses': [_house()],
              'total': 2,
              'next_offset': 20,
            });
          }
          return http.Response('', 404);
        }),
      );
    },
  );
  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design: confirmed feed opens ordinary card and searches only when explicitly requested',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'account.session': 'signed-in',
          'location.cities': json.encode(_catalog),
          'location.city': 'samui',
        });
        final requests = <http.Request>[];
        var researching = false, finished = false, published = false;
        await http.runWithClient(
          () async {
            await launch(tester, width: 600, loadCities: true);
            expect(find.text('Здания Самуи'), findsOneWidget);
            expect(find.text('Примеры объектов на карте'), findsNothing);
            await tester.tap(find.text('Fixture Research Hotel').first);
            await tester.pumpAndSettle();
            expect(
              design == 'glass'
                  ? find.byType(GlassHousePage)
                  : find.byType(HousePage),
              findsOneWidget,
            );
            expect(find.text('Гостиница'), findsOneWidget);
            expect(find.text('1950'), findsWidgets);
            expect(requests.where((r) => r.method == 'POST'), isEmpty);
            expect(find.text('Найти фото'), findsNothing);
            await openBuildingSupplement(tester);
            final action = find.text('Дополнить сведения');
            await tester.scrollUntilVisible(
              action,
              180,
              scrollable: find.byType(Scrollable).last,
            );
            await tester.ensureVisible(action);
            await tester.pumpAndSettle();
            await tester.tap(action);
            await tester.pumpAndSettle();
            expect(find.byType(ResearchDesk), findsOneWidget);
            expect(find.text(ResearchDesk.stages['research']!), findsOneWidget);
            expect(
              requests.where((r) => r.method == 'POST').single.url.path,
              '/v1/feature/$_id/research',
            );
            finished = true;
            // An independent admin publication becomes visible on the next ordinary status read.
            published = true;
            await tester.pump(const Duration(seconds: 3));
            await tester.pumpAndSettle();
            expect(find.byType(ResearchDesk), findsNothing);
            expect(requests.where((r) => r.method == 'POST'), hasLength(1));
            await closeBuildingSupplement(tester);
            final photo = find.byWidgetPredicate(
              (w) => w is HouseImage && w.photo?.url == _photo['url'],
            );
            await tester.scrollUntilVisible(
              photo,
              -220,
              scrollable: buildingDetailScrollable(),
            );
            await tester.pumpAndSettle();
            expect(photo, findsOneWidget);
            // Stored variants are read-only; generating still needs the explicit chooser.
            expect(
              requests.where(
                (r) =>
                    r.method == 'POST' &&
                    r.url.path.startsWith('/v1/illustration/'),
              ),
              isEmpty,
            );
            await tester.tap(find.byKey(const ValueKey('map-building-draw')));
            await tester.pumpAndSettle();
            expect(requests.where((r) => r.method == 'POST'), hasLength(1));
            await tester.tap(find.byKey(const ValueKey('draw-beta')));
            await tester.pumpAndSettle();
            expect(
              requests.where(
                (r) =>
                    r.method == 'POST' &&
                    r.url.path == '/v1/illustration/$_drawing/beta',
              ),
              hasLength(1),
            );
            expect(
              requests.where(
                (r) =>
                    r.url.path == '/v1/house' ||
                    r.url.path.startsWith('/v1/architect') ||
                    r.url.path.startsWith('/v1/purpose'),
              ),
              isEmpty,
            );
            await tester.tap(find.byKey(const ValueKey('building-sheet-back')));
            await tester.pumpAndSettle();
            expect(
              requests.where((r) => r.url.path == '/v1/city/houses').length,
              greaterThanOrEqualTo(2),
            );
          },
          () => MockClient((r) async {
            requests.add(r);
            final path = r.url.path;
            if (path == '/v1/cities') return _json(_catalog);
            if (path == '/v1/city/houses') {
              expect(r.url.queryParameters['city'], 'samui');
              return _json({
                'houses': [_house(image: published)],
                'total': 1,
              });
            }
            if (path == '/v1/feature/$_id/research') {
              expect(r.method, 'POST');
              expect(r.headers['Authorization'], 'Bearer signed-in');
              researching = true;
              return _json({
                ..._detail(status: 'researching'),
                'stage': 'research',
                'photo_status': 'not_tried',
              }, 202);
            }
            if (path == '/v1/feature/$_id')
              return _json({
                ..._detail(
                  status: researching && !finished ? 'researching' : 'partial',
                  image: published,
                ),
                'research_refresh_available': true,
              }, researching && !finished ? 202 : 200);
            if (path == '/v1/illustration/$_drawing/beta')
              return http.Response('', r.method == 'POST' ? 429 : 204);
            return http.Response('', 404);
          }),
        );
      },
    );
  }

  for (final motion in [true, false]) {
    testWidgets(
      'Verified Samui feed photograph: shared flight, motion=$motion',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'location.cities': json.encode(_catalog),
          'location.city': 'samui',
          'appearance.animations': motion,
        });
        final calls = <http.Request>[];
        Finder flight(String part) =>
            find.byKey(ValueKey('house-morph-$part-flight'));
        int details() =>
            calls.where((r) => r.url.path == '/v1/feature/$_id').length;
        await http.runWithClient(
          () async {
            await launch(tester, width: 600, loadCities: true);
            await tester.ensureVisible(
              find.text('Fixture Research Hotel').first,
            );
            await tester.pumpAndSettle();
            await tester.tap(find.text('Fixture Research Hotel').first);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            for (final part in ['photo', 'panel', 'title', 'year']) {
              expect(
                flight(part),
                motion ? findsOneWidget : findsNothing,
                reason: part,
              );
            }
            if (motion) {
              expect(
                details(),
                0,
                reason: 'synchronous feed seed stays unchanged during flight',
              );
              expect(
                tester
                    .widget<HouseImage>(
                      find.descendant(
                        of: flight('photo'),
                        matching: find.byType(HouseImage),
                      ),
                    )
                    .photo
                    ?.url,
                _photo['url'],
              );
              expect(
                find.descendant(
                  of: flight('year'),
                  matching: find.text('1950'),
                ),
                findsOneWidget,
              );
            }
            await tester.pumpAndSettle();
            expect(details(), 1);
            expect(find.byType(GlassHousePage), findsOneWidget);
            await tester.tap(find.byIcon(CupertinoIcons.chevron_back));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            for (final part in ['photo', 'panel', 'title', 'year']) {
              expect(
                flight(part),
                motion ? findsOneWidget : findsNothing,
                reason: 'reverse $part',
              );
            }
            await tester.pumpAndSettle();
            expect(find.byType(GlassHousePage), findsNothing);
            expect(calls.where((r) => r.method != 'GET'), isEmpty);
          },
          () => MockClient((r) async {
            calls.add(r);
            if (r.url.path == '/v1/cities') return _json(_catalog);
            if (r.url.path == '/v1/city/houses')
              return _json({
                'houses': [_house(image: true)],
                'total': 1,
              });
            if (r.url.path == '/v1/feature/$_id')
              return _json(_detail(status: 'known', image: true));
            return http.Response('', 404);
          }),
        );
      },
    );
  }

  testWidgets(
    'Updated Samui year or photo is never substituted during a flight',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'location.cities': json.encode(_catalog),
        'location.city': 'samui',
      });
      final calls = <http.Request>[];
      final changed = {
        ..._detail(status: 'known', image: true),
        'house': {
          ..._house(image: true),
          'r_years_string': '1980',
          'photo': {..._photo, 'url': '/v1/photo/samui-abcdef0123456789'},
        },
      };
      Finder flight(String part) =>
          find.byKey(ValueKey('house-morph-$part-flight'));
      await http.runWithClient(
        () async {
          await launch(tester, width: 600, loadCities: true);
          await tester.ensureVisible(find.text('Fixture Research Hotel').first);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Fixture Research Hotel').first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));
          expect(
            find.descendant(of: flight('year'), matching: find.text('1950')),
            findsOneWidget,
          );
          expect(calls.where((r) => r.url.path == '/v1/feature/$_id'), isEmpty);
          await tester.pumpAndSettle();
          expect(find.text('1980'), findsOneWidget);
          await tester.tap(find.byIcon(CupertinoIcons.chevron_back));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));
          for (final part in ['photo', 'panel', 'title', 'year']) {
            expect(
              flight(part),
              findsNothing,
              reason: 'changed endpoint $part must not fake a return',
            );
          }
          await tester.pumpAndSettle();
          expect(calls.where((r) => r.method != 'GET'), isEmpty);
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == '/v1/cities') return _json(_catalog);
          if (r.url.path == '/v1/city/houses')
            return _json({
              'houses': [_house(image: true)],
              'total': 1,
            });
          if (r.url.path == '/v1/feature/$_id') return _json(changed);
          return http.Response('', 404);
        }),
      );
    },
  );

  testWidgets('Slow Samui GET cannot replace the seed during reverse flight', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'location.cities': json.encode(_catalog),
      'location.city': 'samui',
    });
    final response = Completer<http.Response>();
    final requests = <http.Request>[];
    final changed = {
      ..._detail(status: 'known', image: true),
      'house': {..._house(image: true), 'r_years_string': '1980'},
    };
    Finder flight(String part) =>
        find.byKey(ValueKey('house-morph-$part-flight'));
    await http.runWithClient(
      () async {
        await launch(tester, width: 600, loadCities: true);
        await tester.ensureVisible(find.text('Fixture Research Hotel').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Fixture Research Hotel').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(
          requests.where((r) => r.url.path == '/v1/feature/$_id'),
          hasLength(1),
        );
        expect(find.byType(FeatureHouseLoader), findsOneWidget);
        await tester.tap(find.byIcon(CupertinoIcons.chevron_back));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        response.complete(_json(changed));
        await tester.pump();
        expect(
          find.descendant(of: flight('year'), matching: find.text('1950')),
          findsOneWidget,
        );
        expect(find.text('1980'), findsNothing);
        await tester.pumpAndSettle();
        expect(find.byType(GlassHousePage), findsNothing);
        expect(requests.where((r) => r.method != 'GET'), isEmpty);
      },
      () => MockClient((r) async {
        requests.add(r);
        if (r.url.path == '/v1/cities') return _json(_catalog);
        if (r.url.path == '/v1/city/houses')
          return _json({
            'houses': [_house(image: true)],
            'total': 1,
          });
        if (r.url.path == '/v1/feature/$_id') return response.future;
        return http.Response('', 404);
      }),
    );
  });
  test(
    'Mixed provenance only marks explicitly AI-found or unverified fields',
    () {
      final facts = ResearchFact.parseMap({
        'name': {
          'confidence': 'ai_found',
          'verified': false,
          'source': _source,
        },
        'year': {'verified': false, 'source': _source},
        'purpose': {
          'confidence': 'verified',
          'verified': true,
          'source': _source,
        },
        'style': {'source': _source},
        'architect': {'confidence': 'future_unknown', 'source': _source},
      });
      expect(facts['name']!.aiFound, isTrue);
      expect(facts['years']!.aiFound, isTrue);
      expect(facts['purpose']!.aiFound, isFalse);
      expect(facts['style']!.aiFound, isFalse);
      expect(facts['architect']!.aiFound, isTrue);
      expect(facts['name']!.source?.host, 'example.org');
    },
  );

  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design: cat appears while POST is pending, survives delayed polling, and provenance is adjacent to each uncertain field',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.themeMode': 'dark',
          'appearance.animations': true,
          'account.session': 'signed-in',
          'location.cities': json.encode(_catalog),
          'location.city': 'samui',
        });
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        final posts = Completer<http.Response>();
        final poll = Completer<http.Response>();
        final calls = <http.Request>[];
        var requested = false, finalReady = false, polls = 0;
        final ai = {
          'value': '1950',
          'source': {
            'url': 'https://example.org/year',
            'title': 'Источник года',
          },
          'confidence': 'ai_found',
          'verified': false,
        };
        final mixed = {
          'name': {
            'value': 'Fixture Research Hotel',
            'source': {
              'url': 'https://example.org/name',
              'title': 'Источник названия',
            },
            'confidence': 'ai_found',
            'verified': false,
          },
          'years': ai,
          'purpose': {
            'value': 'Гостиница',
            'source': {
              'url': 'https://example.org/purpose',
              'title': 'Источник назначения',
            },
            'verified': false,
          },
          'architect': {
            'value': 'Fixture architect',
            'source': _source,
            'verified': true,
            'confidence': 'verified',
          },
          'style': {'value': 'Fixture style', 'source': _source},
        };
        Map<String, dynamic> current({
          String status = 'not_found',
          String stage = '',
          bool refresh = true,
        }) => {
          ..._detail(status: status),
          'stage': stage,
          'research_refresh_available': refresh,
          'photo_status': 'not_found',
          'house': {..._house(), if (finalReady) 'research_info': mixed},
          if (finalReady) 'info': mixed,
        };
        Future<void> reveal(Finder finder) async {
          if (finder.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              finder,
              -180,
              scrollable: find.byType(Scrollable).last,
            );
          }
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
        }

        await http.runWithClient(
          () async {
            await launch(tester, width: 600, loadCities: true);
            await tester.tap(find.text('Fixture Research Hotel').first);
            await tester.pumpAndSettle();
            await openBuildingSupplement(tester);
            final button = find.text('Повторить поиск сведений');
            await tester.scrollUntilVisible(
              button,
              170,
              scrollable: find.byType(Scrollable).last,
            );
            await reveal(button);
            await tester.tap(button);
            await tester.pumpAndSettle();
            expect(find.text('Отправляю запрос…'), findsOneWidget);
            expect(find.text('Сведений пока не найдено.'), findsNothing);
            final cat = find.byType(ResearchDesk);
            expect(cat, findsOneWidget);
            final firstCat = tester.state(cat);
            expect(calls.where((r) => r.method == 'POST'), hasLength(1));
            // Actual network latency, not an artificial delay or a timer.
            await tester.pump(const Duration(seconds: 2));
            expect(find.byType(ResearchDesk), findsOneWidget);
            posts.complete(
              _json(
                current(status: 'researching', stage: 'identification'),
                202,
              ),
            );
            await tester.pumpAndSettle();
            expect(find.text('Определяю здание'), findsOneWidget);
            expect(identical(tester.state(cat), firstCat), isTrue);
            await tester.pump(const Duration(seconds: 3));
            await tester.pumpAndSettle();
            expect(polls, 1);
            expect(find.text('Определяю здание'), findsOneWidget);
            expect(identical(tester.state(cat), firstCat), isTrue);
            poll.complete(
              _json(current(status: 'researching', stage: 'photos'), 202),
            );
            await tester.pumpAndSettle();
            expect(find.text(ResearchDesk.stages['photos']!), findsOneWidget);
            expect(identical(tester.state(cat), firstCat), isTrue);
            finalReady = true;
            await tester.pump(const Duration(seconds: 3));
            await tester.pumpAndSettle();
            expect(find.byType(ResearchDesk), findsNothing);
            expect(calls.where((r) => r.method == 'POST'), hasLength(1));
            expect(find.text('Дополнить сведения'), findsNothing);
            await closeBuildingSupplement(tester);
            // Not just one global disclaimer: adjacent field-specific provenance.
            Finder field(String title) => title == 'Год постройки'
                ? find.byKey(const ValueKey('building-primary-year'))
                : find.byWidgetPredicate(
                    (w) => w is SheetFactRow && w.fact.title == title,
                  );
            for (final (label, expected) in [
              ('Назначение', true),
              ('Год постройки', true),
              ('Архитекторы', false),
              ('Стиль', false),
            ]) {
              final row = field(label);
              await reveal(row);
              expect(
                find.descendant(of: row, matching: find.text(aiFoundLabel)),
                expected ? findsOneWidget : findsNothing,
              );
            }
            expect(find.byType(SheetFactRow), findsWidgets);
            final yearRow = field('Год постройки');
            await reveal(yearRow);
            expect(
              find.descendant(
                of: yearRow,
                matching: find.text('Источник: Источник года'),
              ),
              findsOneWidget,
            );
            final context = tester.element(yearRow);
            Navigator.of(context).pop();
            await tester.pumpAndSettle();
            // The owner moved reliability and adjacent attribution to the
            // detail card only; a refreshed search home remains plain.
            expect(find.byType(AiFoundBadge), findsNothing);
            expect(find.text(aiFoundLabel), findsNothing);
            expect(calls.where((r) => r.method == 'POST'), hasLength(1));
          },
          () => MockClient((r) async {
            calls.add(r);
            if (r.url.path == '/v1/cities') return _json(_catalog);
            if (r.url.path == '/v1/city/houses')
              return _json({
                'houses': [
                  {..._house(), if (finalReady) 'research_info': mixed},
                ],
                'total': 1,
              });
            if (r.url.path == '/v1/feature/$_id/research') {
              requested = true;
              return posts.future;
            }
            if (r.url.path == '/v1/feature/$_id') {
              if (finalReady)
                return _json(current(status: 'partial', refresh: false));
              if (requested) {
                polls++;
                return poll.future;
              }
              return _json(current());
            }
            return http.Response('', 404);
          }),
        );
      },
    );
  }

  testWidgets(
    'Research 429 and immediate cached response do not fake progress or submit twice',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.animations': false,
        'account.session': 'signed-in',
        'location.cities': json.encode(_catalog),
        'location.city': 'samui',
      });
      final calls = <http.Request>[];
      var posts = 0;
      var refresh = true;
      final first = Completer<http.Response>();
      await http.runWithClient(
        () async {
          await launch(tester, width: 600, loadCities: true);
          await tester.tap(find.text('Fixture Research Hotel').first);
          await tester.pumpAndSettle();
          await openBuildingSupplement(tester);
          final action = find.text('Повторить поиск сведений');
          await tester.scrollUntilVisible(
            action,
            160,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          await tester.tap(action);
          await tester.pumpAndSettle();
          expect(find.text('Отправляю запрос…'), findsOneWidget);
          expect(find.text('Сведений пока не найдено.'), findsNothing);
          first.complete(http.Response('', 429));
          await tester.pumpAndSettle();
          expect(find.byType(ResearchDesk), findsNothing);
          expect(
            find.text('Поиск временно недоступен. Попробуйте позже.'),
            findsOneWidget,
          );
          expect(posts, 1);
          expect(action, findsNothing);
          await tester.tap(find.text('Проверить состояние'));
          await tester.pumpAndSettle();
          expect(posts, 1);
          expect(action, findsOneWidget);
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          await tester.tap(action);
          await tester.pumpAndSettle();
          expect(posts, 2);
          expect(find.byType(ResearchDesk), findsNothing);
          expect(find.text('Сведений пока не найдено.'), findsOneWidget);
          expect(action, findsNothing);
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == '/v1/cities') return _json(_catalog);
          if (r.url.path == '/v1/city/houses')
            return _json({
              'houses': [_house()],
              'total': 1,
            });
          if (r.url.path == '/v1/feature/$_id') {
            expect(r.url.queryParameters, {'city': 'samui'});
            return _json({
              ..._detail(status: 'not_found'),
              'research_refresh_available': refresh,
              'photo_status': 'not_found',
            });
          }
          if (r.url.path == '/v1/feature/$_id/research') {
            posts++;
            if (posts == 1) return first.future;
            refresh = false;
            return _json({
              ..._detail(status: 'not_found'),
              'research_refresh_available': false,
              'photo_status': 'not_found',
            });
          }
          return http.Response('', 404);
        }),
      );
    },
  );
  for (final owner in [true, false]) {
    testWidgets('server research quota and 429 reason: owner=$owner', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': owner ? 'glass' : 'classic',
        'appearance.animations': false,
        'account.session': 'signed-in',
        'location.cities': json.encode(_catalog),
        'location.city': 'samui',
      });
      int gets = 0, posts = 0;
      Map<String, dynamic> quota({bool busy = false, int remaining = 2}) => {
        'enabled': true,
        'unlimited': owner,
        'busy': busy,
        'reset_at': '2026-12-31T00:00:00Z',
        if (!owner) 'personal_remaining': remaining,
        if (!owner) 'global_remaining': remaining == 0 ? 8 : 10,
      };
      await http.runWithClient(
        () async {
          await launch(tester, width: 600, loadCities: true);
          await tester.tap(find.text('Fixture Research Hotel').first);
          await tester.pumpAndSettle();
          expect(gets, 1);
          expect(posts, 0);
          await openBuildingSupplement(tester);
          final quotaLabel = find.text(
            owner
                ? 'Лимит поиска для администратора не установлен'
                : 'Осталось сегодня: 2',
          );
          if (quotaLabel.evaluate().isEmpty)
            await tester.scrollUntilVisible(
              quotaLabel,
              120,
              scrollable: find.byType(Scrollable).first,
            );
          await tester.ensureVisible(quotaLabel);
          await tester.pumpAndSettle();
          expect(quotaLabel.hitTestable(), findsOneWidget);
          expect(
            find.text('Лимит поиска для администратора не установлен'),
            owner ? findsOneWidget : findsNothing,
          );
          expect(
            find.text('Осталось сегодня: 2'),
            owner ? findsNothing : findsOneWidget,
          );
          expect(
            find.text('Общий остаток: 10'),
            owner ? findsNothing : findsOneWidget,
          );
          expect(
            find.textContaining('Обновление лимита:'),
            owner ? findsNothing : findsOneWidget,
          );
          final action = find.text('Повторить поиск сведений');
          await tester.scrollUntilVisible(
            action,
            160,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          await tester.tap(action);
          await tester.pumpAndSettle();
          expect(posts, 1);
          expect(find.byType(ResearchDesk), findsNothing);
          expect(action, findsNothing);
          expect(
            find.text(
              owner
                  ? 'Сейчас выполняются два поиска. Попробуйте позже.'
                  : 'Дневной лимит поиска исчерпан.',
            ),
            findsWidgets,
          );
          expect(
            find.text('Осталось сегодня: 0'),
            owner ? findsNothing : findsOneWidget,
          );
          final check = find.text('Проверить состояние');
          await tester.scrollUntilVisible(
            check,
            100,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.ensureVisible(check);
          await tester.pumpAndSettle();
          await tester.tap(check);
          await tester.pumpAndSettle();
          expect(posts, 1);
          expect(gets, 2);
          expect(action, findsOneWidget);
        },
        () => MockClient((r) async {
          if (r.url.path == '/v1/cities') return _json(_catalog);
          if (r.url.path == '/v1/city/houses')
            return _json({
              'houses': [_house()],
              'total': 1,
            });
          if (r.url.path == '/v1/research/quota') {
            expect(r.method, 'GET');
            expect(r.headers['authorization'], 'Bearer signed-in');
            gets++;
            return _json(quota());
          }
          if (r.url.path == '/v1/feature/$_id/research') {
            expect(r.method, 'POST');
            posts++;
            return _json({
              'reason': owner ? 'busy' : 'daily_limit',
              'quota': quota(busy: owner, remaining: 0),
            }, 429);
          }
          if (r.url.path == '/v1/feature/$_id')
            return _json({
              ..._detail(status: 'not_found'),
              'research_refresh_available': true,
              'photo_status': 'not_found',
            });
          return http.Response('', 404);
        }),
      );
    });
  }

  test('quota parsing never infers administrator from malformed data', () {
    final json = {
      'enabled': true,
      'unlimited': false,
      'busy': false,
      'reset_at': '2026-12-31T00:00:00Z',
    };
    expect(ResearchQuota.tryParse(json), isNull);
    expect(
      ResearchQuota.tryParse({...json, 'unlimited': true})!.personalRemaining,
      isNull,
    );
    expect(ResearchQuota.tryParse({...json, 'unlimited': 'true'}), isNull);
  });
  testWidgets(
    'Unsigned visitors see the sign-in action, not quota or a paid POST',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.animations': false,
        'location.cities': json.encode(_catalog),
        'location.city': 'samui',
      });
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await launch(tester, width: 600, loadCities: true);
          await tester.tap(find.text('Fixture Research Hotel').first);
          await tester.pumpAndSettle();
          await openBuildingSupplement(tester);
          expect(
            find.text('Войдите, чтобы искать недостающие сведения.'),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('research-quota-status')),
            findsNothing,
          );
          expect(
            calls.where((r) => r.url.path == '/v1/research/quota'),
            isEmpty,
          );
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == '/v1/cities') return _json(_catalog);
          if (r.url.path == '/v1/city/houses')
            return _json({
              'houses': [_house()],
              'total': 1,
            });
          if (r.url.path == '/v1/feature/$_id')
            return _json(_detail(status: 'metadata_only'));
          return http.Response('', 404);
        }),
      );
    },
  );
  const osm = {
    'decision': 'accepted',
    'scope': 'site',
    'name': 'Public Cafe Fixture',
    'purpose': 'amenity:cafe',
    'address': '123 Fixture Road',
    'locality': 'Samui',
    'source_id': 'node/123',
    'source_url': 'https://www.openstreetmap.org/node/123',
    'snapshot': '2026-12-29T21:22:51Z',
    'provenance': 'osm',
    'reason': 'unique_public_poi_inside',
  };
  test('OSM evidence is separate, rejects untrusted URLs and suppresses rejected identity', () {
    final accepted = OsmEvidence.fromJson(osm);
    expect(accepted.category, 'Кафе');
    expect(accepted.scope, 'site');
    expect(accepted.source!.host, 'www.openstreetmap.org');
    final rejected = OsmEvidence.fromJson({
      ...osm,
      'decision': 'rejected',
      'reason': 'ambiguous_poi',
    });
    expect(rejected.name, isEmpty);
    expect(rejected.address, isEmpty);
    expect(rejected.source, isNull);
    expect(
      () => OsmEvidence.fromJson({
        ...osm,
        'source_url': 'https://attacker.example/node/123',
      }),
      throwsFormatException,
    );
  });

  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design: treasures settings persist independently and read only accepted OSM site evidence',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'appearance.themeMode': 'dark',
          'location.cities': json.encode(_catalog),
          'location.city': 'samui',
        });
        final requests = <http.Request>[];
        await http.runWithClient(
          () async {
            await launch(tester, width: 390, loadCities: true);
            await tester.tap(find.text('Fixture Research Hotel').first);
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey('osm-evidence-panel')),
              findsNothing,
            );
            expect(requests.where((r) => r.url.path.endsWith('/osm')), isEmpty);
            Navigator.of(tester.element(find.byType(FeatureHouseLoader))).pop();
            await tester.pumpAndSettle();
            await tester.tap(find.text('Настройки').last);
            await tester.pumpAndSettle();
            await openCompactSettingsSection(tester, 'research');
            final toggle = find.byKey(
              const ValueKey('hidden-treasures-switch'),
            );
            await tester.scrollUntilVisible(
              toggle,
              200,
              scrollable: find.byType(Scrollable).last,
            );
            await tester.ensureVisible(toggle);
            await tester.pumpAndSettle();
            await tester.tap(toggle);
            await tester.pumpAndSettle();
            final select = find.text('Расширенная');
            await tester.scrollUntilVisible(
              select,
              90,
              scrollable: find.byType(Scrollable).last,
            );
            await tester.ensureVisible(select);
            await tester.pumpAndSettle();
            await tester.tap(select);
            await tester.pumpAndSettle();
            final cubit = tester.element(toggle).read<CityCubit>();
            expect(cubit.hiddenTreasures, isTrue);
            expect(cubit.accuracy, ResearchAccuracy.expanded);
            expect(cubit.state.id, 'samui');
            final restored = await CityCubit.load();
            expect(restored.hiddenTreasures, isTrue);
            expect(restored.accuracy, ResearchAccuracy.expanded);
            await restored.close();
            expect(requests.where((r) => r.url.path.endsWith('/osm')), isEmpty);
            expect(requests.where((r) => r.method == 'POST'), isEmpty);
            await returnToSettingsRoot(tester);
            await tester.tap(find.text('Поиск').last);
            await tester.pumpAndSettle();
            await tester.tap(find.text('Fixture Research Hotel').first);
            await tester.pumpAndSettle();
            // Keep the building fact on its own card and inspect site evidence
            // through the canonical supplement surface.
            expect(find.text('Гостиница'), findsOneWidget);
            await openBuildingSupplement(tester);
            await tester.scrollUntilVisible(
              find.text('Объект в здании'),
              120,
              scrollable: find.byType(Scrollable).last,
            );
            await tester.pumpAndSettle();
            expect(find.text('Объект в здании'), findsOneWidget);
            expect(find.text('Public Cafe Fixture'), findsOneWidget);
            expect(find.text('Категория карты: Кафе'), findsOneWidget);
            expect(
              find.textContaining(
                'не обязательно название или назначение всего здания',
              ),
              findsOneWidget,
            );
            expect(
              requests.where((r) => r.url.path.endsWith('/osm')),
              hasLength(1),
            );
            expect(requests.where((r) => r.method == 'POST'), isEmpty);
            // Disabling beta immediately removes the evidence without altering the building.
            await cubit.setHiddenTreasures(false);
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey('osm-evidence-panel')),
              findsNothing,
            );
            expect(find.text('Public Cafe Fixture'), findsNothing);
            await closeBuildingSupplement(tester);
            await tester.scrollUntilVisible(
              find.text('Гостиница'),
              -120,
              scrollable: find.byType(Scrollable).last,
            );
            await tester.pumpAndSettle();
            expect(find.text('Гостиница'), findsOneWidget);
            expect(cubit.state.id, 'samui');
          },
          () => MockClient((r) async {
            requests.add(r);
            if (r.url.path == '/v1/cities') return _json(_catalog);
            if (r.url.path == '/v1/city/houses')
              return _json({
                'houses': [_house()],
                'total': 1,
              });
            if (r.url.path == '/v1/feature/$_id') return _json(_detail());
            if (r.url.path == '/v1/feature/$_id/osm') {
              expect(r.method, 'GET');
              expect(r.url.queryParameters['city'], 'samui');
              return _json(osm);
            }
            return http.Response('', 404);
          }),
        );
      },
    );
  }

  const sameAddressEvidence = {
    'scope': 'site',
    'relationship': 'official_name_at_same_address',
    'name': '4U Resort Koh Samui',
    'address': '124/11 Moo 3, Ko Samui District, Surat Thani 84310',
    'category': 'resort',
    'source_url': 'https://www.4uresortsamui.com/contact/',
    'publisher': '4U Resort Koh Samui',
    'license':
        'public factual identifiers only; no content or image license asserted',
    'checked_at': '2026-12-30',
  };
  const registryEvidence = {
    'scope': 'site',
    'relationship': 'reviewed_site_match',
    'name': 'วัดคีรีวงการาม',
    'category': 'religious_site',
    'source_id': '6230',
    'source_url': 'https://culturalenvi.onep.go.th/site/detail/6230',
    'catalog_url':
        'https://data.go.th/en/dataset/https-culturalenvi-onep-go-th',
    'publisher': 'Office of Natural Resources and Environmental Policy and Planning (ONEP), Thailand',
    'license': 'Creative Commons Attributions (version unspecified in catalog)',
    'checked_at': '2026-12-30',
    'source_lat': 9.4559,
    'source_lon': 99.9358,
    'distance_to_osm_m': 46.4,
  };
  test('Reviewed site evidence is optional, strictly scoped, and does not replace OSM', () {
    final parsed = OsmEvidence.fromJson({
      ...osm,
      'site_evidence': sameAddressEvidence,
    });
    expect(parsed.name, osm['name']);
    expect(parsed.address, osm['address']);
    expect(parsed.siteEvidence!.name, '4U Resort Koh Samui');
    expect(OsmEvidence.fromJson(osm).siteEvidence, isNull);
    expect(
      OsmEvidence.fromJson({
        ...osm,
        'decision': 'rejected',
        'site_evidence': sameAddressEvidence,
      }).siteEvidence,
      isNull,
    );
    expect(
      OsmEvidence.fromJson({
        ...osm,
        'scope': 'building',
        'site_evidence': sameAddressEvidence,
      }).siteEvidence,
      isNull,
    );
    for (final bad in [
      {...sameAddressEvidence, 'scope': 'building'},
      {...sameAddressEvidence, 'relationship': 'new_building_identity'},
      {...sameAddressEvidence, 'source_url': 'javascript:alert(1)'},
      {
        ...sameAddressEvidence,
        'source_url': 'https://trusted.example@evil.example/test',
      },
      {...sameAddressEvidence, 'publisher': ''},
    ]) {
      final data = OsmEvidence.fromJson({...osm, 'site_evidence': bad});
      expect(data.siteEvidence, isNull);
      expect(data.name, osm['name']);
    }
  });

  for (final design in ['glass', 'classic']) {
    for (final width in [320.0, 390.0]) {
      testWidgets(
        '$design $width: reviewed public place remains a separate attributed source',
        (tester) async {
          SharedPreferences.setMockInitialValues({
            'appearance.design': design,
            'appearance.animations': false,
            'appearance.themeMode': width == 320 ? 'dark' : 'light',
            'location.hidden_treasures_beta': true,
            'location.cities': json.encode(_catalog),
            'location.city': 'samui',
          });
          final requests = <http.Request>[];
          final sameAddress = width == 320;
          await http.runWithClient(
            () async {
              await launch(tester, width: width, loadCities: true);
              await tester.tap(find.text('Fixture Research Hotel').first);
              await tester.pumpAndSettle();
              expect(find.text('Fixture Research Hotel'), findsWidgets);
              expect(find.text('Гостиница'), findsOneWidget);
              expect(find.text('1950'), findsOneWidget);
              await openBuildingSupplement(tester);
              await tester.scrollUntilVisible(
                find.text('Public Cafe Fixture'),
                120,
                scrollable: find.byType(Scrollable).last,
              );
              await tester.pumpAndSettle();
              expect(find.text('Public Cafe Fixture'), findsOneWidget);
              expect(
                find.byKey(const ValueKey('reviewed-site-evidence')),
                findsOneWidget,
              );
              expect(find.text('Сведения о месте'), findsOneWidget);
              expect(
                find.text(
                  sameAddress ? '4U Resort Koh Samui' : 'วัดคีรีวงการาม',
                ),
                findsOneWidget,
              );
              expect(
                find.textContaining(
                  sameAddress
                      ? 'тождество конкретного здания'
                      : 'не контур отдельного здания',
                ),
                findsOneWidget,
              );
              expect(find.text('Проверено: 30.12.2026'), findsOneWidget);
              if (sameAddress) {
                expect(find.text('Официальный сайт'), findsOneWidget);
              } else {
                expect(find.text('Запись в реестре'), findsOneWidget);
                expect(
                  find.text('Каталог и условия использования'),
                  findsOneWidget,
                );
                expect(
                  find.textContaining('Creative Commons Attribution'),
                  findsOneWidget,
                );
              }
              expect(tester.takeException(), isNull);
              expect(
                requests.where((r) => r.url.path.endsWith('/osm')),
                hasLength(1),
              );
              expect(requests.where((r) => r.method == 'POST'), isEmpty);
            },
            () => MockClient((r) async {
              requests.add(r);
              if (r.url.path == '/v1/cities') return _json(_catalog);
              if (r.url.path == '/v1/city/houses')
                return _json({
                  'houses': [_house()],
                  'total': 1,
                });
              if (r.url.path == '/v1/feature/$_id') return _json(_detail());
              if (r.url.path == '/v1/feature/$_id/osm')
                return _json({
                  ...osm,
                  'site_evidence': sameAddress
                      ? sameAddressEvidence
                      : registryEvidence,
                });
              return http.Response('', 404);
            }),
          );
        },
      );
    }
  }

  const operatorEvidence = {
    'scope': 'site',
    'relationship': 'reviewed_operator_site',
    'name': 'Fixture Island Restaurant',
    'category': 'restaurant',
    'address': 'Fixture public address',
    'source_url': 'https://restaurant.example/contact',
    'publisher': 'Fixture Operator',
    'corroborating_source_url': 'https://island-guide.example/restaurant',
    'corroborating_publisher': 'Fixture Island Guide',
    'address_source_url': 'https://restaurant.example/contact',
    'license':
        'public factual identifiers only; no content or image license asserted',
    'checked_at': '2026-12-30',
  };
  test('Operator site evidence requires an independent HTTPS source, never changes building', () {
    final evidence = OsmEvidence.fromJson({
      ...osm,
      'site_evidence': operatorEvidence,
    });
    expect(evidence.name, osm['name']);
    expect(evidence.address, osm['address']);
    expect(
      evidence.siteEvidence!.corroboratingSource!.host,
      'island-guide.example',
    );
    expect(evidence.siteEvidence!.unresolvedLabel, false);
    for (final bad in [
      {...operatorEvidence, 'scope': 'building'},
      {...operatorEvidence, 'corroborating_publisher': ''},
      {...operatorEvidence, 'corroborating_source_url': ''},
      {
        ...operatorEvidence,
        'corroborating_source_url': 'http://island-guide.example/',
      },
      {
        ...operatorEvidence,
        'corroborating_source_url': 'https://restaurant.example/other',
      },
      {
        ...operatorEvidence,
        'corroborating_source_url': 'https://trusted.example@evil.example/',
      },
      {...operatorEvidence, 'mapped_name_status': 'former_site_name'},
    ]) {
      final parsed = OsmEvidence.fromJson({...osm, 'site_evidence': bad});
      expect(parsed.siteEvidence, isNull);
      expect(parsed.name, osm['name']);
    }
    expect(
      OsmEvidence.fromJson({
        ...osm,
        'scope': 'building',
        'site_evidence': operatorEvidence,
      }).siteEvidence,
      isNull,
    );
    expect(
      OsmEvidence.fromJson({
        ...osm,
        'decision': 'rejected',
        'site_evidence': operatorEvidence,
      }).siteEvidence,
      isNull,
    );
  });
  for (final design in ['glass', 'classic']) {
    for (final width in [320.0, 390.0]) {
      testWidgets(
        '$design $width: operator + independent site evidence remains distinct from building',
        (tester) async {
          SharedPreferences.setMockInitialValues({
            'appearance.design': design,
            'appearance.animations': false,
            'appearance.themeMode': width == 320 ? 'dark' : 'light',
            'location.hidden_treasures_beta': true,
            'location.cities': json.encode(_catalog),
            'location.city': 'samui',
          });
          final requests = <http.Request>[];
          await http.runWithClient(
            () async {
              await launch(tester, width: width, loadCities: true);
              await tester.tap(find.text('Fixture Research Hotel').first);
              await tester.pumpAndSettle();
              expect(find.text('Fixture Research Hotel'), findsWidgets);
              final year = find.text('1950');
              await tester.scrollUntilVisible(
                year,
                130,
                scrollable: find.byType(Scrollable).last,
              );
              expect(year, findsOneWidget);
              final purpose = find.text('Гостиница');
              await tester.scrollUntilVisible(
                purpose,
                -130,
                scrollable: find.byType(Scrollable).last,
              );
              expect(purpose, findsOneWidget);
              expect(find.text('Public Cafe Fixture'), findsNothing);
              expect(
                find.byKey(const ValueKey('unknown-building-disclosure')),
                findsNothing,
              );
              await tester.scrollUntilVisible(
                find.text('Fixture Island Restaurant'),
                -130,
                scrollable: find.byType(Scrollable).last,
              );
              final evidence = find.byKey(
                const ValueKey('reviewed-site-evidence'),
              );
              expect(evidence, findsOneWidget);
              expect(
                find.text('Оператор и независимый источник'),
                findsNothing,
              );
              expect(find.text('Fixture Island Restaurant'), findsOneWidget);
              expect(find.text('Ресторан'), findsOneWidget);
              expect(
                find.text('Место в здании, не данные о здании'),
                findsOneWidget,
              );
              final sources = find.text('Источники места');
              // With the primary year/address above this section, align the
              // source control away from the Classic floating bottom bar.
              await Scrollable.ensureVisible(
                tester.element(sources),
                alignment: .25,
              );
              await tester.pumpAndSettle();
              expect(sources.hitTestable(), findsOneWidget);
              await tester.tap(sources);
              await tester.pumpAndSettle();
              expect(
                find.text('Оператор и независимый источник'),
                findsOneWidget,
              );
              expect(find.text('Официальный сайт'), findsOneWidget);
              expect(
                find.text('Независимый источник: Fixture Island Guide'),
                findsOneWidget,
              );
              expect(find.text('Источник адреса'), findsOneWidget);
              await openBuildingSupplement(tester);
              final mapData = find.text('Подпись и данные карты');
              await tester.scrollUntilVisible(
                mapData,
                150,
                scrollable: find.byType(Scrollable).last,
              );
              await tester.ensureVisible(mapData);
              await tester.pumpAndSettle();
              await tester.tap(mapData);
              await tester.pumpAndSettle();
              expect(find.text('Public Cafe Fixture'), findsOneWidget);
              expect(find.text('Запись в реестре'), findsNothing);
              expect(requests.where((r) => r.method == 'POST'), isEmpty);
              expect(
                requests.where((r) => r.url.path.endsWith('/osm')),
                hasLength(1),
              );
              expect(tester.takeException(), isNull);
            },
            () => MockClient((r) async {
              requests.add(r);
              if (r.url.path == '/v1/cities') return _json(_catalog);
              if (r.url.path == '/v1/city/houses')
                return _json({
                  'houses': [_house()],
                  'total': 1,
                });
              if (r.url.path == '/v1/feature/$_id') return _json(_detail());
              if (r.url.path == '/v1/feature/$_id/osm')
                return _json({...osm, 'site_evidence': operatorEvidence});
              return http.Response('', 404);
            }),
          );
        },
      );
    }
  }

  // Public read-only GET fixtures recorded from server 0.21.3 on 30 Dec.
  Map<String, dynamic> placeFixture(String id, String kind) =>
      json.decode(File('test/fixtures/place-$id-$kind.json').readAsStringSync())
          as Map<String, dynamic>;
  test('Only unknown fields collapse: conflicts and any known fact stay', () {
    Set<String> known(Map<String, dynamic> raw) {
      final house = HouseData.fromJson(raw, cityId: 'samui');
      return {
        for (final fact in buildingCardFacts(house, house.purpose))
          if (fact.known) fact.field,
      };
    }

    final original =
        placeFixture('528060872', 'detail')['house'] as Map<String, dynamic>;
    expect(known(original), isEmpty);
    final facts = original['building_facts'] as Map;
    for (final field in [
      {
        'confidence': 'conflict',
        'sources': [
          {'value': '1900', 'source': _source, 'confidence': 'source_reported'},
        ],
      },
      {'confidence': 'verified', 'value': '1950'},
      {'confidence': 'map_derived', 'value': '1950'},
      {'confidence': 'source_reported', 'value': '1950'},
      {'confidence': 'ai_found', 'value': '1950'},
    ]) {
      final changed = {
        ...original,
        'building_facts': {...facts, 'years': field},
      };
      expect(known(changed), {'years'});
    }
    expect(known(placeFixture('179791388', 'detail')['house']), isNotEmpty);
  });

  for (final design in ['glass', 'classic']) {
    for (final (number, width) in [
      ('528060872', 320.0),
      ('532746570', 390.0),
    ]) {
      testWidgets(
        '$design $width actual reviewed site takes priority without changing building',
        (tester) async {
          SharedPreferences.setMockInitialValues({
            'appearance.design': design,
            if (width == 390) 'account.session': 'owner',
            'appearance.animations': design == 'glass' && width == 390,
            'appearance.themeMode': width == 320 ? 'dark' : 'light',
            'location.hidden_treasures_beta': true,
            'location.cities': json.encode(_catalog),
            'location.city': 'samui',
          });
          final detail = placeFixture(number, 'detail');
          final raw = placeFixture(number, 'osm');
          final id = detail['id'] as String;
          final site = raw['site_evidence'] as Map;
          final calls = <http.Request>[];
          await http.runWithClient(
            () async {
              await launch(tester, width: width, loadCities: true);
              final field = find.byType(EditableText);
              await tester.tap(field);
              await tester.enterText(field, site['name'] as String);
              await tester.pump(const Duration(milliseconds: 300));
              await tester.pumpAndSettle();
              await tester.tap(find.byKey(ValueKey('suggestion-$id')));
              await tester.pumpAndSettle();
              expect(find.byType(FeatureHouseLoader), findsOneWidget);
              expect(find.text('Здание'), findsWidgets);
              final summary = find.byKey(
                const ValueKey('reviewed-site-evidence'),
              );
              final unknown = find.byKey(
                const ValueKey('building-sheet-completion'),
              );
              expect(summary, findsOneWidget);
              final siteTitle = find.descendant(
                of: summary,
                matching: find.text(site['name']),
              );
              expect(tester.getTopLeft(siteTitle).dy, greaterThanOrEqualTo(0));
              expect(tester.getBottomLeft(siteTitle).dy, lessThan(844));
              expect(
                find.descendant(of: summary, matching: find.text(site['name'])),
                findsOneWidget,
              );
              expect(
                find.descendant(
                  of: summary,
                  matching: find.text(
                    site['category'] == 'hotel' ? 'Гостиница' : 'Ресторан',
                  ),
                ),
                findsOneWidget,
              );
              expect(
                find.text('Место в здании, не данные о здании'),
                findsOneWidget,
              );
              if (site['address'] != null) {
                expect(
                  find.descendant(
                    of: summary,
                    matching: find.text('Адрес места: ${site['address']}'),
                  ),
                  findsOneWidget,
                );
              } else {
                expect(
                  find.descendant(
                    of: summary,
                    matching: find.textContaining('Адрес места:'),
                  ),
                  findsNothing,
                );
              }
              expect(unknown, findsOneWidget);
              expect(
                find.byKey(const ValueKey('building-primary-year')),
                findsOneWidget,
              );
              expect(
                find.descendant(
                  of: find.byKey(const ValueKey('building-primary-year')),
                  matching: find.text('Год неизвестен'),
                ),
                findsOneWidget,
              );
              expect(find.textContaining('Архитекторы'), findsNothing);
              expect(find.text('Официальный сайт'), findsNothing);
              expect(
                tester.getTopLeft(summary).dy,
                lessThan(tester.getTopLeft(unknown).dy),
              );
              final sources = find.text('Источники места');
              await tester.ensureVisible(sources);
              await tester.pumpAndSettle();
              await tester.tap(sources);
              await tester.pumpAndSettle();
              expect(find.text('Официальный сайт'), findsOneWidget);
              expect(
                find.text('Издатель: ${site['publisher']}'),
                findsOneWidget,
              );
              expect(find.text('Проверено: 30.12.2026'), findsOneWidget);
              expect(
                find.text(
                  'Только общедоступные факты; права на текст и изображения не заявлены',
                ),
                findsOneWidget,
              );
              expect(
                find.text(
                  'Независимый источник: ${site['corroborating_publisher']}',
                ),
                findsOneWidget,
              );
              await tester.ensureVisible(sources);
              await tester.pumpAndSettle();
              await tester.tap(sources);
              await tester.pumpAndSettle();
              await openBuildingSupplement(tester);
              expect(find.textContaining('Год постройки'), findsOneWidget);
              expect(find.textContaining('Архитекторы'), findsOneWidget);
              expect(find.text('Пока неизвестно'), findsWidgets);
              await closeBuildingSupplement(tester);
              expect(
                find.byKey(const ValueKey('building-primary-year')),
                findsOneWidget,
              );
              expect(
                find.descendant(
                  of: find.byKey(const ValueKey('building-primary-year')),
                  matching: find.text('Год неизвестен'),
                ),
                findsOneWidget,
              );
              expect(
                find.byKey(const ValueKey('house-jump-nearby')),
                findsNothing,
              );
              if (width == 390) {
                await openBuildingSupplement(tester);
                final action = find.text('Исследовать объект в здании · Бета');
                await tester.scrollUntilVisible(
                  action,
                  150,
                  scrollable: find.byType(Scrollable).last,
                );
                await tester.ensureVisible(action);
                await tester.pumpAndSettle();
                expect(action, findsOneWidget);
                final trace = find.byKey(
                  const ValueKey('owner-research-trace'),
                );
                await tester.scrollUntilVisible(
                  trace,
                  150,
                  scrollable: find.byType(Scrollable).last,
                );
                expect(trace, findsOneWidget);
                await closeBuildingSupplement(tester);
              }
              expect(
                calls.where((r) => r.url.path == '/v1/feature/$id/osm'),
                hasLength(1),
              );
              expect(calls.where((r) => r.method != 'GET'), isEmpty);
              if (design == 'glass' && width == 390) {
                final drag = await tester.startGesture(const Offset(2, 270));
                await drag.moveBy(const Offset(120, 0));
                await tester.pump();
                await drag.moveBy(const Offset(230, 0));
                await tester.pump(const Duration(milliseconds: 60));
                await drag.up();
              } else if (design == 'glass') {
                await tester.tap(find.byIcon(CupertinoIcons.chevron_back));
              } else {
                await tester.tap(
                  find.byKey(const ValueKey('building-sheet-back')),
                );
              }
              await tester.pumpAndSettle();
              expect(find.byType(FeatureHouseLoader), findsNothing);
              expect(calls.where((r) => r.method != 'GET'), isEmpty);
              expect(tester.takeException(), isNull);
            },
            () => MockClient((r) async {
              calls.add(r);
              if (r.url.path == '/v1/cities') return _json(_catalog);
              if (r.url.path == '/v1/city/houses')
                return _json({'houses': [], 'total': 0});
              if (r.url.path == '/v1/suggest')
                return _json({'suggestions': []});
              if (r.url.path == '/v1/osm/search')
                return _json({
                  'enabled': true,
                  'results': [
                    {
                      'feature_id': id,
                      'identity': raw,
                      'lat': detail['lat'],
                      'lon': detail['lon'],
                    },
                  ],
                });
              if (r.url.path == '/v1/feature/$id') return _json(detail);
              if (r.url.path == '/v1/research/quota')
                return _json({
                  'enabled': true,
                  'unlimited': true,
                  'busy': false,
                  'reset_at': '2026-12-31T00:00:00Z',
                  'managed_retrieval_available': true,
                  'pilot_remaining': 1,
                });
              if (r.url.path == '/v1/feature/$id/research/traces')
                return _json({'runs': [], 'total': 0});
              if (r.url.path == '/v1/feature/$id/osm') return _json(raw);
              return http.Response('', 404);
            }),
          );
        },
      );
    }
    testWidgets(
      '$design actual physical pagoda retains visible facts and never receives site-only summary',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'location.hidden_treasures_beta': true,
          'location.cities': json.encode(_catalog),
          'location.city': 'samui',
        });
        final detail = placeFixture('179791388', 'detail');
        final raw = placeFixture('179791388', 'osm');
        final id = detail['id'] as String;
        final calls = <http.Request>[];
        await http.runWithClient(
          () async {
            await launch(tester, width: 390, loadCities: true);
            await tester.tap(find.text('วัดพระเจดีย์แหลมสอ').first);
            await tester.pumpAndSettle();
            final purpose = find.text('Буддийская пагода-реликварий');
            await tester.scrollUntilVisible(
              purpose,
              120,
              scrollable: find.byType(Scrollable).last,
            );
            expect(purpose, findsOneWidget);
            final style = find.text('Архитектура Шривиджая');
            await tester.scrollUntilVisible(
              style,
              120,
              scrollable: find.byType(Scrollable).last,
            );
            expect(style, findsOneWidget);
            // Known facts remain on the card; unknown facts are in its supplement.
            expect(
              find.byKey(const ValueKey('building-primary-year')),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: find.byKey(const ValueKey('building-primary-year')),
                matching: find.text('Год неизвестен'),
              ),
              findsOneWidget,
            );
            await openBuildingSupplement(tester);
            expect(find.text('Год постройки'), findsOneWidget);
            expect(find.text('Пока неизвестно'), findsWidgets);
            expect(
              find.byKey(const ValueKey('reviewed-site-evidence')),
              findsNothing,
            );
            expect(calls.where((r) => r.method != 'GET'), isEmpty);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            calls.add(r);
            if (r.url.path == '/v1/cities') return _json(_catalog);
            if (r.url.path == '/v1/city/houses')
              return _json({
                'houses': [detail['house']],
                'total': 1,
              });
            if (r.url.path == '/v1/feature/$id') return _json(detail);
            if (r.url.path == '/v1/feature/$id/osm') return _json(raw);
            if (r.url.path.contains('/approximate'))
              return http.Response('', 204);
            return http.Response('', 404);
          }),
        );
      },
    );
  }

  test(
    'temporal reviewed evidence cannot replace OSM identity or unlock search',
    () {
      final former = {
        ...sameAddressEvidence,
        'relationship': 'operator_confirmed_former_site_name',
        'mapped_name_status': 'former_site_name',
        'historical_name': 'Nora Chaweng',
        'location_evidence_kind': 'published_plus_code_pointer',
        'location_evidence_url': 'https://example.org/location',
      };
      final data = OsmEvidence.fromJson({...osm, 'site_evidence': former});
      expect(data.name, osm['name']);
      expect(data.siteEvidence?.historicalName, 'Nora Chaweng');
      expect(data.siteEvidence?.unresolvedLabel, isTrue);
      expect(data.siteEvidence?.locationEvidence?.host, 'example.org');
      final sameAddress = OsmEvidence.fromJson({
        ...osm,
        'site_evidence': {
          ...sameAddressEvidence,
          'mapped_name_status': 'historical_site_label',
          'historical_name': 'Samui Beach Resort',
          'historical_name_source_url':
              'https://www.oyster.com/thailand/hotels/samui-beach-resort/',
        },
      });
      expect(sameAddress.siteEvidence?.historicalName, 'Samui Beach Resort');
      expect(sameAddress.siteEvidence?.unresolvedLabel, isTrue);
      expect(
        sameAddress.siteEvidence?.historicalNameSource?.host,
        'www.oyster.com',
      );
      expect(
        OsmEvidence.fromJson({
          ...osm,
          'site_evidence': {
            ...former,
            'mapped_name_status': 'generic_site_descriptor',
          },
        }).siteEvidence,
        isNull,
      );
      final blocked = FeatureDetail({
        ..._detail(status: 'metadata_only'),
        'research_block_reason': 'site_identity_label_unresolved',
        'managed_refresh_available': true,
        'managed_site_available': true,
      });
      expect(blocked.siteIdentityUnresolved, isTrue);
      expect(blocked.managedRefreshAvailable, isFalse);
      expect(blocked.managedSiteAvailable, isFalse);
      expect(blocked.buildingStatus, 'metadata_only');
      expect(blocked.house?.year, '1950');
    },
  );

  for (final design in ['glass', 'classic']) {
    for (final enabled in [true, false]) {
      testWidgets(
        '$design temporal site keeps building facts and blocks paid search (beta $enabled)',
        (tester) async {
          SharedPreferences.setMockInitialValues({
            'appearance.design': design,
            'appearance.animations': false,
            if (enabled) 'account.session': 'owner',
            'appearance.themeMode': enabled ? 'dark' : 'light',
            'location.hidden_treasures_beta': enabled,
            'location.cities': json.encode(_catalog),
            'location.city': 'samui',
          });
          final requests = <http.Request>[];
          await http.runWithClient(
            () async {
              await launch(
                tester,
                width: enabled ? 320 : 390,
                loadCities: true,
              );
              await tester.tap(find.text('Fixture Research Hotel').first);
              await tester.pumpAndSettle();
              expect(find.text('1950'), findsOneWidget);
              expect(find.text('Гостиница'), findsOneWidget);
              await openBuildingSupplement(tester);
              await tester.scrollUntilVisible(
                find.textContaining(
                  'Название места на карте требует уточнения',
                ),
                120,
                scrollable: find.byType(Scrollable).last,
              );
              await tester.pumpAndSettle();
              expect(
                find.textContaining(
                  'Название места на карте требует уточнения',
                ),
                findsOneWidget,
              );
              expect(find.text('Найти сведения'), findsNothing);
              expect(
                find.text('Войдите, чтобы запустить поиск сведений.'),
                findsNothing,
              );
              expect(find.text('Управляемый поиск · Бета'), findsNothing);
              expect(
                find.text('Исследовать объект в здании · Бета'),
                findsNothing,
              );
              expect(
                find.text('Местный источник'),
                enabled ? findsOneWidget : findsNothing,
              );
              expect(find.text('Запись в реестре'), findsNothing);
              expect(
                requests.where((r) => r.url.path.endsWith('/osm')),
                hasLength(enabled ? 1 : 0),
              );
              expect(requests.where((r) => r.method == 'POST'), isEmpty);
              expect(tester.takeException(), isNull);
            },
            () => MockClient((r) async {
              requests.add(r);
              if (r.url.path == '/v1/cities') return _json(_catalog);
              if (r.url.path == '/v1/city/houses')
                return _json({
                  'houses': [_house()],
                  'total': 1,
                });
              if (r.url.path == '/v1/research/quota')
                return _json({
                  'enabled': true,
                  'unlimited': true,
                  'busy': false,
                  'managed_retrieval_available': true,
                  'pilot_remaining': 7,
                  'reset_at': '2026-12-31T00:00:00Z',
                });
              if (r.url.path == '/v1/feature/$_id')
                return _json({
                  ..._detail(status: 'metadata_only'),
                  'research_block_reason': 'site_identity_label_unresolved',
                  'managed_refresh_available': true,
                  'managed_site_available': true,
                });
              if (r.url.path == '/v1/feature/$_id/osm')
                return _json({
                  ...osm,
                  'site_evidence': {
                    ...registryEvidence,
                    'relationship': 'reviewed_public_shrine_site',
                    'mapped_name_status': 'generic_site_descriptor',
                    'name': 'Reviewed Shrine Fixture',
                  },
                });
              return http.Response('', 404);
            }),
          );
        },
      );
    }
  }

  for (final response in [
    _json({...osm, 'decision': 'rejected', 'reason': 'ambiguous_poi'}),
    http.Response('', 404),
    http.Response('', 500),
  ]) {
    testWidgets(
      'OSM rejection/unavailable/error ${response.statusCode} never replaces building',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.animations': false,
          'location.hidden_treasures_beta': true,
          'location.cities': json.encode(_catalog),
          'location.city': 'samui',
        });
        await http.runWithClient(
          () async {
            await launch(tester, width: 390, loadCities: true);
            await tester.tap(find.text('Fixture Research Hotel').first);
            await tester.pumpAndSettle();
            expect(find.text('Public Cafe Fixture'), findsNothing);
            expect(find.text('Гостиница'), findsOneWidget);
            await openBuildingSupplement(tester);
            expect(
              find.textContaining(switch (response.statusCode) {
                200 => 'Однозначное совпадение не найдено',
                404 => 'сервер не поддерживает',
                _ => 'Не удалось проверить данные карты',
              }),
              findsOneWidget,
            );
          },
          () => MockClient((r) async {
            expect(r.method, 'GET');
            if (r.url.path == '/v1/cities') return _json(_catalog);
            if (r.url.path == '/v1/city/houses')
              return _json({
                'houses': [_house()],
                'total': 1,
              });
            if (r.url.path == '/v1/feature/$_id') return _json(_detail());
            if (r.url.path == '/v1/feature/$_id/osm') return response;
            return http.Response('', 404);
          }),
        );
      },
    );
  }

  for (final owner in [true, false]) {
    testWidgets(
      'Managed explicit opt-in owner=$owner uses actual mode and no duplicate paid calls',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.animations': false,
          'account.session': 'session',
          'location.hidden_treasures_beta': true,
          'location.research_accuracy': 'expanded',
          'location.cities': json.encode(_catalog),
          'location.city': 'samui',
        });
        final posts = <http.Request>[];
        bool returned = false, complete = false;
        final pending = Completer<http.Response>();
        Map<String, dynamic> result() => {
          ..._detail(
            status: complete
                ? 'partial'
                : returned
                ? 'researching'
                : 'not_found',
          ),
          'research_refresh_available': !returned,
          'managed_refresh_available': !returned,
          'photo_status': 'not_found',
          if (returned) ...{
            'research_algorithm': 'managed',
            'research_accuracy': 'expanded',
            'stage': complete ? 'done' : 'reading_sources',
          },
        };
        await http.runWithClient(
          () async {
            await launch(tester, width: 600, loadCities: true);
            await tester.tap(find.text('Fixture Research Hotel').first);
            await tester.pumpAndSettle();
            await openBuildingSupplement(tester);
            final action = find.text('Управляемый поиск · Бета');
            expect(action, owner ? findsOneWidget : findsNothing);
            expect(find.text('Повторить поиск сведений'), findsOneWidget);
            expect(posts, isEmpty);
            if (!owner) return;
            await tester.scrollUntilVisible(
              action,
              160,
              scrollable: find.byType(Scrollable).last,
            );
            await tester.ensureVisible(action);
            await tester.pumpAndSettle();
            await tester.tap(action);
            await tester.pumpAndSettle();
            expect(find.text('Отправляю запрос…'), findsOneWidget);
            expect(posts, hasLength(1));
            expect(posts.single.url.queryParameters, {
              'city': 'samui',
              'algorithm': 'managed',
              'accuracy': 'expanded',
            });
            expect(action, findsNothing);
            returned = true;
            pending.complete(_json(result(), 202));
            await tester.pumpAndSettle();
            expect(find.text('Читаю источники'), findsOneWidget);
            expect(find.text('Точность: Расширенная'), findsOneWidget);
            complete = true;
            await tester.pump(const Duration(seconds: 3));
            await tester.pumpAndSettle();
            expect(find.byType(ResearchDesk), findsNothing);
            expect(posts, hasLength(1));
            expect(action, findsNothing);
          },
          () => MockClient((r) async {
            if (r.url.path == '/v1/cities') return _json(_catalog);
            if (r.url.path == '/v1/city/houses')
              return _json({
                'houses': [_house()],
                'total': 1,
              });
            if (r.url.path == '/v1/research/quota')
              return _json({
                'enabled': true,
                'unlimited': owner,
                'busy': false,
                'reset_at': '2026-12-31T00:00:00Z',
                'managed_retrieval_available': owner,
                if (!owner) 'personal_remaining': 2,
                if (!owner) 'global_remaining': 10,
              });
            if (r.url.path == '/v1/feature/$_id') return _json(result());
            if (r.url.path == '/v1/feature/$_id/research') {
              posts.add(r);
              return pending.future;
            }
            return http.Response('', 404);
          }),
        );
      },
    );
  }
  testWidgets(
    'Opted-in OSM search opens unnamed site as ordinary building; site-only managed facts never become building history',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.animations': false,
        'account.session': 'owner',
        'location.hidden_treasures_beta': true,
        'location.cities': json.encode(_catalog),
        'location.city': 'samui',
      });
      int osmSearches = 0, posts = 0;
      bool complete = false;
      final siteFact = {
        'value': 'Fixture site serves coffee',
        'source': _source,
        'confidence': 'ai_found',
        'verified': false,
      };
      final building = {
        'city_id': 'samui',
        'feature_id': _id,
        'r_name': '',
        'r_adress': '',
        'lat': 9.46582,
        'lon': 100.04539,
      };
      Map<String, dynamic> detail() => {
        'id': _id,
        'city': 'samui',
        'status': complete ? 'partial' : 'metadata_only',
        'reason': 'unidentified_building',
        'house': building,
        'building_status': 'metadata_only',
        'building_reason': 'unidentified_building',
        'managed_site_available': !complete,
        'site_source_id': 'node/123',
        if (complete) ...{
          'research_algorithm': 'managed',
          'research_accuracy': 'balanced',
          'research_scope': 'site',
          'site_status': 'partial',
          'site_info': {
            'purpose': siteFact,
            'year': {
              'value': '1900',
              'source': _source,
              'confidence': 'verified',
            },
          },
        },
      };
      await http.runWithClient(
        () async {
          await launch(tester, width: 600, loadCities: true);
          final field = find.byType(EditableText);
          await tester.tap(field);
          await tester.enterText(field, 'Public Cafe');
          await tester.pump(const Duration(milliseconds: 250));
          await tester.pumpAndSettle();
          expect(osmSearches, 1);
          final suggestion = find.byKey(const ValueKey('suggestion-$_id'));
          expect(suggestion, findsOneWidget);
          expect(find.text('Public Cafe Fixture'), findsOneWidget);
          expect(find.text('OpenStreetMap · объект в здании'), findsOneWidget);
          await tester.tap(suggestion);
          await tester.pumpAndSettle();
          expect(find.byType(FeatureHouseLoader), findsOneWidget);
          expect(find.text('Здание без названия'), findsWidgets);
          await openBuildingSupplement(tester);
          expect(find.text('Public Cafe Fixture'), findsOneWidget);
          expect(find.text('Найти сведения'), findsNothing);
          final action = find.text('Исследовать объект в здании · Бета');
          expect(action, findsOneWidget);
          expect(posts, 0);
          await tester.scrollUntilVisible(
            action,
            130,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          await tester.tap(action);
          await tester.pumpAndSettle();
          expect(posts, 1);
          expect(find.text('Сведения об объекте в здании'), findsOneWidget);
          expect(find.text('Fixture site serves coffee'), findsOneWidget);
          expect(find.text(aiFoundLabel), findsOneWidget);
          expect(find.text('1900'), findsNothing);
          expect(find.text('Здание без названия'), findsWidgets);
          expect(find.text('Найти сведения'), findsNothing);
          expect(action, findsNothing);
        },
        () => MockClient((r) async {
          if (r.url.path == '/v1/cities') return _json(_catalog);
          if (r.url.path == '/v1/city/houses')
            return _json({'houses': [], 'total': 0});
          if (r.url.path == '/v1/suggest') return _json({'suggestions': []});
          if (r.url.path == '/v1/osm/search') {
            expect(r.method, 'GET');
            osmSearches++;
            return _json({
              'enabled': true,
              'results': [
                {
                  'feature_id': _id,
                  'identity': osm,
                  'lat': 9.46,
                  'lon': 100.04,
                },
              ],
            });
          }
          if (r.url.path == '/v1/feature/$_id/osm') return _json(osm);
          if (r.url.path == '/v1/research/quota')
            return _json({
              'enabled': true,
              'unlimited': true,
              'busy': false,
              'reset_at': '2026-12-31T00:00:00Z',
              'managed_retrieval_available': true,
            });
          if (r.url.path == '/v1/feature/$_id') {
            expect(r.url.queryParameters, {'city': 'samui', 'enrichment': '1'});
            return _json(detail());
          }
          if (r.url.path == '/v1/feature/$_id/research') {
            expect(r.url.queryParameters, {
              'city': 'samui',
              'algorithm': 'managed',
              'accuracy': 'balanced',
            });
            posts++;
            complete = true;
            return _json(detail());
          }
          return http.Response('', 404);
        }),
      );
    },
  );
  for (final startRemaining in [0, 1]) {
    testWidgets(
      'Pilot quota $startRemaining and explicit 429 stop managed only, never retry automatically',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.animations': false,
          'account.session': 'owner',
          'location.hidden_treasures_beta': true,
          'location.cities': json.encode(_catalog),
          'location.city': 'samui',
        });
        int posts = 0, remaining = startRemaining;
        Map<String, dynamic> quota() => {
          'enabled': true,
          'unlimited': true,
          'busy': false,
          'reset_at': '2026-12-31T00:00:00Z',
          'managed_retrieval_available': true,
          'pilot_remaining': remaining,
        };
        await http.runWithClient(
          () async {
            await launch(tester, width: 600, loadCities: true);
            await tester.tap(find.text('Fixture Research Hotel').first);
            await tester.pumpAndSettle();
            await openBuildingSupplement(tester);
            expect(
              find.text(
                'Осталось запусков экспериментального пилота: $remaining',
              ),
              findsOneWidget,
            );
            final action = find.text('Управляемый поиск · Бета');
            final classic = find.text('Повторить поиск сведений');
            expect(action, startRemaining == 0 ? findsNothing : findsOneWidget);
            expect(classic, findsOneWidget);
            expect(posts, 0);
            if (startRemaining == 1) {
              await tester.scrollUntilVisible(
                action,
                160,
                scrollable: find.byType(Scrollable).last,
              );
              await tester.ensureVisible(action);
              await tester.pumpAndSettle();
              await tester.tap(action);
              await tester.pumpAndSettle();
              expect(
                find.text(
                  'Лимит экспериментального пилота исчерпан. Обычный поиск остаётся доступным.',
                ),
                findsOneWidget,
              );
              expect(posts, 1);
              expect(action, findsNothing);
              expect(classic, findsOneWidget);
              await tester.pump(const Duration(seconds: 12));
              await tester.pumpAndSettle();
              expect(posts, 1);
            }
          },
          () => MockClient((r) async {
            if (r.url.path == '/v1/cities') return _json(_catalog);
            if (r.url.path == '/v1/city/houses')
              return _json({
                'houses': [_house()],
                'total': 1,
              });
            if (r.url.path == '/v1/feature/$_id')
              return _json({
                ..._detail(status: 'not_found'),
                'research_refresh_available': true,
                'managed_refresh_available': true,
                'photo_status': 'not_found',
              });
            if (r.url.path == '/v1/research/quota') return _json(quota());
            if (r.url.path == '/v1/feature/$_id/research') {
              posts++;
              remaining = 0;
              return _json({
                'reason': 'managed_pilot_limit',
                'quota': quota(),
              }, 429);
            }
            return http.Response('', 404);
          }),
        );
      },
    );
  }
  testWidgets(
    'Close an active research card and reopen: loader resumes current server stage without another POST',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.animations': false,
        'account.session': 'owner',
        'location.cities': json.encode(_catalog),
        'location.city': 'samui',
      });
      int posts = 0, detailGets = 0;
      bool started = false;
      await http.runWithClient(
        () async {
          await launch(tester, width: 390, loadCities: true);
          await tester.tap(find.text('Fixture Research Hotel').first);
          await tester.pumpAndSettle();
          await openBuildingSupplement(tester);
          final action = find.text('Найти сведения');
          await tester.scrollUntilVisible(
            action,
            150,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          await tester.tap(action);
          await tester.pumpAndSettle();
          expect(find.text('Ищу сведения'), findsOneWidget);
          expect(find.text('Карточку можно закрыть'), findsOneWidget);
          expect(posts, 1);
          await closeBuildingSupplement(tester);
          Navigator.of(tester.element(find.byType(FeatureHouseLoader))).pop();
          await tester.pumpAndSettle();
          final before = detailGets;
          await tester.pump(const Duration(seconds: 4));
          await tester.pumpAndSettle();
          expect(detailGets, before);
          await tester.tap(find.text('Fixture Research Hotel').first);
          await tester.pumpAndSettle();
          await openBuildingSupplement(tester);
          expect(find.text('Сверяю источники'), findsOneWidget);
          expect(posts, 1);
          expect(detailGets, before + 1);
          expect(action, findsNothing);
        },
        () => MockClient((r) async {
          if (r.url.path == '/v1/cities') return _json(_catalog);
          if (r.url.path == '/v1/city/houses')
            return _json({
              'houses': [_house()],
              'total': 1,
            });
          if (r.url.path == '/v1/feature/$_id') {
            detailGets++;
            return _json({
              ..._detail(status: started ? 'researching' : 'metadata_only'),
              if (started) 'stage': 'checking_sources',
            });
          }
          if (r.url.path == '/v1/feature/$_id/research') {
            posts++;
            started = true;
            return _json({
              ..._detail(status: 'researching'),
              'stage': 'research',
            }, 202);
          }
          return http.Response('', 404);
        }),
      );
    },
  );
}
