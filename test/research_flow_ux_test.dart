import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/feature_house_loader.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';

import 'building_detail_navigation.dart';
import 'launch.dart';

import 'purpose_view.dart';

const _id = 'samui-osm-way-1';
const _feature = '/v1/feature/$_id';
const _house = {
  'city_id': 'samui',
  'feature_id': _id,
  'r_name': 'Дом из каталога',
  'r_adress': 'Samui',
  'purpose': {'now': 'Школа'},
};
const _source = {'title': 'Архив', 'url': 'https://example.org/archive'};

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response _detail(String status, [Map<String, Object> fields = const {}]) =>
    _json({
      'id': _id,
      'city': 'samui',
      'status': status,
      ...fields,
    }, status == 'researching' ? 202 : 200);

void main() {
  for (final design in ['classic', 'glass']) {
    testWidgets(
      '$design research keeps the card and checks a paused stage read-only',
      (tester) async {
        final catalog = {
          'cities': [
            City.spb.toJson(),
            {
              'id': 'samui',
              'name': 'Самуи',
              'lat': 9.5,
              'lon': 100.0,
              'zoom': 12,
              'bounds': [99.89, 9.4, 100.13, 9.62],
              'footprints': true,
              'photo_search_enabled': true,
              'purpose_search_enabled': true,
            },
          ],
        };
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.themeMode': design == 'glass' ? 'dark' : 'light',
          'appearance.animations': design == 'glass',
          'account.session': 'signed-in',
          'location.cities': jsonEncode(catalog),
          'location.city': 'samui',
        });
        if (design == 'glass') {
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
        }

        final start = Completer<http.Response>();
        final check = Completer<http.Response>();
        final writes = <String>[];
        var reads = 0;
        var finished = false;
        final client = MockClient((request) async {
          final path = request.url.path;
          if (request.method != 'GET') writes.add(path);
          if (path == '/v1/cities') return _json(catalog);
          if (path == '/v1/city/houses')
            return _json({
              'houses': [_house],
              'total': 1,
            });
          if (path == '$_feature/research') {
            expect(request.url.queryParameters, {'city': 'samui'});
            return start.future;
          }
          if (path == '$_feature/purpose') {
            expect(request.method, 'POST');
            expect(request.url.queryParameters, {'city': 'samui'});
            return _detail('known', {
              'purpose_status': 'ready',
              'house': {
                ..._house,
                'purpose': {'now': 'Музей', 'was': 'Школа'},
              },
              'sources': [
                {
                  'url': 'https://example.org/purpose',
                  'title': 'Источник назначения',
                },
              ],
            });
          }
          if (path == _feature) {
            expect(request.method, 'GET');
            expect(request.url.queryParameters, {'city': 'samui'});
            switch (++reads) {
              case 1:
                return _detail('metadata_only', {
                  'house': {..._house, 'r_years_string': '1891'},
                  'sources': [_source],
                });
              case 2:
                return http.Response('', 503);
              case 3:
                return check.future;
              default:
                if (!finished)
                  return _detail('researching', {'stage': 'saving'});
                return _detail('known', {
                  'purpose_search_available': true,
                  'house': {
                    ..._house,
                    'purpose': {'now': 'Музей'},
                    'r_years_string': '1892',
                  },
                });
            }
          }
          return http.Response('', 404);
        });

        await http.runWithClient(() async {
          final width = design == 'classic' ? 320.0 : 390.0;
          await launch(
            tester,
            width: 390,
            loadCities: true,
            precacheFeaturedPhotos: false,
          );
          Future<void> openCard({bool running = false}) async {
            final tile = find.text('Дом из каталога').first;
            await Scrollable.ensureVisible(
              tester.element(tile),
              alignment: .35,
            );
            await tester.pumpAndSettle();
            await tester.tap(tile.hitTestable());
            if (running) {
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 480));
              await tester.pump();
            } else {
              await tester.pumpAndSettle();
            }
            if (running) {
              final supplement = find.byKey(const ValueKey('building-sheet-completion'));
              await revealBuildingFact(tester, supplement);
              await tester.tap(supplement);
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 480));
              await tester.pump();
            } else {
              await openBuildingSupplement(tester);
            }
          }

          final desk = find.byType(ResearchDesk);
          final action = find.text('Найти сведения');
          final retry = find.text('Проверить состояние');
          await openCard();
          await tester.scrollUntilVisible(
            action,
            150,
            scrollable: buildingDetailScrollable(),
          );
          await Scrollable.ensureVisible(tester.element(action), alignment: .4);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('feature-photo-panel')),
            findsNothing,
          );
          await tester.tap(action);
          await tester.pump();
          await tester.pump();
          expect(find.text('Отправляю запрос…').hitTestable(), findsOneWidget);
          expect(action, findsNothing);
          expect(writes, ['$_feature/research']);
          final firstDesk = tester.state(desk);
          await tester.pump(const Duration(seconds: 8));
          expect(tester.state(desk), same(firstDesk));
          start.complete(_detail('researching', {'stage': 'research'}));
          await tester.pumpAndSettle();
          expect(find.text('Ищу сведения'), findsOneWidget);
          expect(find.descendant(of: find.byType(BuildingCardFacts), matching: find.text('1891')), findsOneWidget);
          expect(find.text('Архив'), findsNothing);
          final disclosure = find.byKey(
            const ValueKey('building-data-disclosure'),
          );
          if (disclosure.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              disclosure,
              150,
              scrollable: buildingDetailScrollable(),
            );
          }
          await tester.ensureVisible(disclosure);
          await tester.tap(find.text('Об источниках и данных'));
          await tester.pumpAndSettle();
          expect(find.text('Архив'), findsOneWidget);
          expect(tester.state(desk), same(firstDesk));
          await tester.tap(find.text('Об источниках и данных'));
          await tester.pumpAndSettle();
          expect(find.text('Архив'), findsNothing);

          await tester.pump(const Duration(seconds: 3));
          await tester.pumpAndSettle();
          expect(find.text('Последний известный этап'), findsOneWidget);
          expect(find.text('Проверить состояние фото'), findsNothing);
          expect(find.text('Проверить состояние назначения'), findsNothing);
          await Scrollable.ensureVisible(tester.element(retry), alignment: .4);
          await tester.pumpAndSettle();
          await tester.tap(retry);
          await tester.pump();
          await tester.pump();
          expect(reads, 3);
          expect(find.text('Проверяю состояние…'), findsOneWidget);
          expect(tester.widget<ResearchDesk>(desk).active, isFalse);
          expect(tester.state(desk), same(firstDesk));
          expect(retry, findsNothing);
          expect(action, findsNothing);
          check.complete(_detail('researching', {'stage': 'checking_sources'}));
          await tester.pumpAndSettle();
          expect(find.text('Сверяю источники'), findsOneWidget);
          expect(tester.state(desk), same(firstDesk));

          await closeBuildingSupplement(tester);
          Navigator.of(tester.element(find.byType(FeatureHouseLoader))).pop();
          await tester.pumpAndSettle();
          await tester.pump(const Duration(seconds: 12));
          expect(reads, 3);
          if (design == 'glass') {
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
          }
          tester.view.physicalSize = Size(width, 640);
          await tester.pumpAndSettle();
          await openCard(running: true);
          final stage = find.text('Сохраняю сведения');
          await Scrollable.ensureVisible(tester.element(stage), alignment: .4);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 480));
          expect(stage.hitTestable(), findsOneWidget);
          // The compact supplement can keep the stage visible even at its
          // top. Return to the actual card while its durable job continues.
          await closeBuildingSupplement(tester);
          final scroll = tester.state<ScrollableState>(buildingDetailScrollable()).position;
          scroll.jumpTo(scroll.minScrollExtent);
          await tester.pump();
          expect(stage.hitTestable(), findsNothing);
          expect(action, findsNothing);
          for (var poll = 0; poll < 100; poll++) {
            await tester.pump(const Duration(seconds: 3));
          }
          await tester.pumpAndSettle();
          final pausedAt = reads;
          await tester.pump(const Duration(seconds: 30));
          expect(reads, pausedAt);
          expect(scroll.pixels, scroll.minScrollExtent);
          await openBuildingSupplement(tester);
          await tester.scrollUntilVisible(
            retry,
            150,
            scrollable: buildingDetailScrollable(),
          );
          expect(find.text('Последний известный этап'), findsOneWidget);
          expect(find.text('Проверить состояние фото'), findsNothing);
          expect(find.text('Проверить состояние назначения'), findsNothing);
          finished = true;
          await Scrollable.ensureVisible(tester.element(retry), alignment: .4);
          await tester.pumpAndSettle();
          await tester.tap(retry);
          await tester.pumpAndSettle();
          expect(desk, findsNothing);
          await closeBuildingSupplement(tester);
          await tester.scrollUntilVisible(
            find.text('Музей'),
            -150,
            scrollable: buildingDetailScrollable(),
          );
          expect(find.text('Музей'), findsOneWidget);
          expect(find.descendant(of: find.byType(BuildingCardFacts), matching: find.text('1892')), findsOneWidget);
          expect(find.text('Школа'), findsNothing);
          expect(writes, ['$_feature/research']);
          expect(reads, pausedAt + 1);
          await openBuildingSupplement(tester);
          final purpose = find.text('Найти назначение');
          await tester.scrollUntilVisible(
            purpose,
            150,
            scrollable: buildingDetailScrollable(),
          );
          await Scrollable.ensureVisible(
            tester.element(purpose),
            alignment: .4,
          );
          await tester.pumpAndSettle();
          await tester.tap(purpose);
          await tester.pumpAndSettle();
          expect(find.text('Источник назначения'), findsNothing);
          if (disclosure.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              disclosure,
              150,
              scrollable: buildingDetailScrollable(),
            );
          }
          await tester.ensureVisible(disclosure);
          await tester.tap(find.text('Об источниках и данных'));
          await tester.pumpAndSettle();
          expect(find.text('Источник назначения'), findsOneWidget);
          expect(purpose, findsNothing);
          await tester.pump(const Duration(seconds: 6));
          expect(reads, pausedAt + 1);
          expect(writes, ['$_feature/research', '$_feature/purpose']);
        }, () => client);
      },
    );
  }

  testWidgets('a purpose poll that loses the job cannot start it again', (
    tester,
  ) async {
    const path = '/v1/purpose/0a1b';
    SharedPreferences.setMockInitialValues({'account.session': 'signed-in'});
    final account = await AccountCubit.load();
    addTearDown(account.close);
    final methods = <String>[];
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          BlocProvider.value(
            value: account,
            child: MaterialApp(
              home: Scaffold(
                body: purposeView(
                  const HouseData(
                    name: 'Дом',
                    address: '',
                    purposeUrl: path,
                    purpose: HousePurpose(was: 'Школа'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(methods, ['GET']);
        expect(find.text('Найти назначение'), findsOneWidget);
        await tester.tap(find.text('Найти назначение'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Ищу назначение здания'), findsOneWidget);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(find.text('Школа'), findsOneWidget);
        expect(find.text('Ищу назначение здания'), findsNothing);
        expect(find.text('Найти назначение'), findsNothing);
        expect(methods, ['GET', 'POST', 'GET']);
      },
      () => MockClient((request) async {
        expect(request.url.path, path);
        methods.add(request.method);
        expect(
          request.headers['X-Steria-Intent'],
          request.method == 'POST' ? 'explicit-search' : null,
        );
        return http.Response('', request.method == 'GET' ? 204 : 202);
      }),
    );
  });
}
