import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';
import 'package:steriaf/ui/widgets/house_picture_switch.dart';

import 'launch.dart';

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
const _drawing = 'samui-0123456789abcdef';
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
        'year': {'value': '1950', 'source': _source},
      },
    };
http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(json.encode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test(
    'Samui only accepts licensed proxied photo and matching drawing IDs',
    () {
      final verified = HouseData.fromJson(_house(image: true), cityId: 'samui');
      expect(verified.photo?.credit, contains('CC BY-SA'));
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
      expect(unlicensed.illustration, isNull);
      expect(unlicensed.illustrationBeta, isNull);
      expect(verified.signInTarget, 'steria-feature://samui/$_id');
    },
  );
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
      var failing = false;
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
          expect(
            requests.where((r) => r.url.queryParameters['offset'] == '20'),
            hasLength(1),
          );
          expect(find.text('Second fixture'), findsOneWidget);
          failing = true;
          tester
              .element(find.text('Second fixture'))
              .read<CityCubit>()
              .notifyFeedChanged();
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
          expect(requests.where((r) => r.method != 'GET'), isEmpty);
        },
        () => MockClient((r) async {
          requests.add(r);
          if (r.url.path == '/v1/cities') return _json(_catalog);
          if (r.url.path == '/v1/city/houses') {
            if (failing) return http.Response('', 503);
            if (r.url.queryParameters['offset'] == '20')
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
        var researching = false, finished = false;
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
            final action = find.text('Найти фото');
            await tester.scrollUntilVisible(
              action,
              180,
              scrollable: find.byType(Scrollable).last,
            );
            await tester.tap(action);
            await tester.pumpAndSettle();
            expect(find.byType(ResearchDesk), findsOneWidget);
            expect(find.text(ResearchDesk.stages['photos']!), findsOneWidget);
            expect(
              requests.where((r) => r.method == 'POST').single.url.path,
              '/v1/feature/$_id/research',
            );
            finished = true;
            await tester.pump(const Duration(seconds: 3));
            await tester.pumpAndSettle();
            expect(find.byType(ResearchDesk), findsNothing);
            expect(requests.where((r) => r.method == 'POST'), hasLength(1));
            final photoChoice = find.byKey(
              const ValueKey('picture-choice-photo'),
            );
            await tester.scrollUntilVisible(
              photoChoice,
              -220,
              scrollable: find.byType(Scrollable).last,
            );
            await tester.pumpAndSettle();
            expect(
              tester
                  .widget<HousePictureSwitch>(find.byType(HousePictureSwitch))
                  .selected,
              PictureChoice.photo,
            );
            expect(
              find.byKey(const ValueKey('picture-choice-beta')),
              findsOneWidget,
            );
            expect(
              requests.where((r) => r.url.path.startsWith('/v1/illustration')),
              isEmpty,
            );
            await tester.tap(find.byKey(const ValueKey('picture-choice-beta')));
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
            Navigator.of(tester.element(find.byType(HousePictureSwitch))).pop();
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
                'houses': [_house(image: finished)],
                'total': 1,
              });
            }
            if (path == '/v1/feature/$_id/research') {
              expect(r.method, 'POST');
              expect(r.headers['Authorization'], 'Bearer signed-in');
              researching = true;
              return _json(_detail(status: 'researching'), 202);
            }
            if (path == '/v1/feature/$_id')
              return _json(
                _detail(
                  status: researching && !finished ? 'researching' : 'partial',
                  image: finished,
                ),
                researching && !finished ? 202 : 200,
              );
            if (path == '/v1/illustration/$_drawing/beta')
              return http.Response('', r.method == 'POST' ? 429 : 204);
            return http.Response('', 404);
          }),
        );
      },
    );
  }
}
