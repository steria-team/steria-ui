import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/map/research_trace.dart';
import 'package:steriaf/ui/widgets/metropolis_house_loader.dart';
import 'package:steriaf/ui/widgets/moscow_research_panel.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';
import 'package:steriaf/ui/widgets/building_reliability.dart';

import 'launch.dart';
import 'metropolises_test.dart' as fixture;
import 'city_photo_parity_test.dart' as photo;
import 'building_facts_test.dart' as evidence;

Map<String, dynamic> _catalog({bool enabled = true}) => {
  'cities': [
    for (final city in photo.catalog()['cities'])
      {...city as Map, if (city['id'] == 'msk') 'research_enabled': enabled},
  ],
};
Map<String, dynamic> _quota({
  bool owner = true,
  int remaining = 2,
  int reserved = 0,
  bool busy = false,
}) => {
  'enabled': true,
  'unlimited': owner,
  'busy': busy,
  'reset_at': '2026-12-31T00:00:00Z',
  if (!owner) ...{'personal_remaining': 3, 'global_remaining': 20},
  'moscow_managed_retrieval_available': owner,
  if (owner) 'moscow_pilot_remaining': remaining,
  if (owner) 'moscow_pilot_reserved_milli_rub': reserved,
  'managed_retrieval_available': false,
};
Map<String, dynamic> _facts({bool ready = false}) => {
  'name': evidence.fact('Parity msk', 'source_reported'),
  'address': evidence.fact('Новая улица, 1', 'map_derived'),
  'years': ready
      ? {
          ...evidence.fact('1925', 'verified', conflict: true),
          'sources': [
            evidence.claim('1925', 'verified', url: 'https://example.org/new'),
            evidence.claim(
              '1920',
              'source_reported',
              url: 'https://example.org/old',
            ),
          ],
        }
      : evidence.fact('1920', 'source_reported'),
  'architect': evidence.fact('Исторический архитектор', 'source_reported'),
  'purpose': evidence.fact('Текущее назначение', 'source_reported'),
};
Map<String, dynamic> _house({bool ready = false}) => {
  ...photo.house('msk'),
  'building_facts': _facts(ready: ready),
};
Map<String, dynamic> _detail(String status, {bool eligible = true}) => {
  ...fixture.detail('msk'),
  'status': status,
  'building_status': 'known',
  'house': _house(ready: status == 'partial'),
  'building_facts': _facts(ready: status == 'partial'),
  'managed_refresh_available': eligible,
  'research_refresh_available': eligible,
  if (status != 'known') ...{
    'research_scope': 'building',
    'research_algorithm': 'managed',
    'research_accuracy': 'strict',
  },
  if (status == 'researching') 'stage': 'reading_sources',
  if (status == 'partial') 'reason': 'moscow_pilot_already_used',
};

void main() {
  test('Moscow POST requires the explicit path and cannot reuse Samui algorithm parameters', () async {
    final calls = <http.Request>[];
    await http.runWithClient(
      () async {
        final repo = CityFeatureRepository();
        await expectLater(
          repo.detail('msk', fixture.id('msk'), session: 'owner'),
          throwsA(isA<FeatureRequestFailure>()),
        );
        await expectLater(
          repo.detail(
            'bangkok',
            fixture.id('bangkok'),
            session: 'owner',
            moscowManaged: true,
          ),
          throwsFormatException,
        );
        await expectLater(
          repo.detail(
            'msk',
            fixture.id('msk'),
            session: 'owner',
            moscowManaged: true,
            accuracy: 'expanded',
          ),
          throwsFormatException,
        );
        expect(calls, isEmpty);
        await repo.detail(
          'msk',
          fixture.id('msk'),
          session: 'owner',
          moscowManaged: true,
        );
        expect(calls.single.method, 'POST');
        expect(calls.single.url.queryParameters, {
          'city': 'msk',
          'algorithm': 'managed',
          'accuracy': 'strict',
        });
        expect(calls.single.headers['authorization'], 'Bearer owner');
      },
      () => MockClient((r) async {
        calls.add(r);
        return fixture.jsonResponse(_detail('researching'), 202);
      }),
    );
    final quota = ResearchQuota.tryParse(_quota())!;
    expect(quota.moscowManagedRetrievalAvailable, isTrue);
    expect(quota.moscowPilotRemaining, 2);
    expect(quota.moscowPilotReservedMilliRub, 0);
    expect(quota.managedRetrievalAvailable, isFalse);
    expect(
      ResearchQuota.tryParse({
        ..._quota(owner: false),
        'moscow_managed_retrieval_available': true,
        'moscow_pilot_remaining': 9,
      })?.moscowManagedRetrievalAvailable,
      isFalse,
    );
    expect(ResearchTraceRetrieval.fromJson({'language': 'ru'}).language, 'ru');
  });

  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design: explicit Moscow research, close/reopen, immutable sources and terminal conflict',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'appearance.themeMode': design == 'glass' ? 'dark' : 'light',
          'location.city': 'msk',
          'location.cities': json.encode(_catalog()),
          'account.session': 'owner',
        });
        final calls = <http.Request>[];
        var status = 'known', posted = 0;
        Future<void> reveal(Finder target) async {
          if (target.evaluate().isEmpty)
            await tester.scrollUntilVisible(
              target,
              180,
              scrollable: find.byType(Scrollable).first,
            );
          await tester.ensureVisible(target.first);
          await tester.pumpAndSettle();
        }

        await http.runWithClient(
          () async {
            await launch(
              tester,
              width: design == 'glass' ? 320 : 390,
              loadCities: true,
            );
            await tester.tap(find.text('Parity msk').first);
            await tester.pumpAndSettle();
            expect(posted, 0);
            await reveal(find.text('1920'));
            expect(find.text('1920'), findsOneWidget);
            final button = find.text('Поиск сведений');
            await reveal(button);
            expect(find.text('Осталось объектов в пилоте: 2'), findsOneWidget);
            await tester.tap(button);
            await tester.pump(const Duration(milliseconds: 100));
            expect(posted, 1);
            expect(find.byType(ResearchDesk), findsOneWidget);
            expect(find.text('Читаю источники'), findsOneWidget);
            final loader = find.byType(MetropolisHouseLoader);
            Navigator.of(tester.element(loader)).pop();
            await tester.pumpAndSettle();
            await tester.tap(find.text('Parity msk').first);
            await tester.pumpAndSettle();
            expect(posted, 1);
            status = 'partial';
            await tester.pump(const Duration(seconds: 3));
            await tester.pumpAndSettle();
            final list = find
                .descendant(of: loader, matching: find.byType(Scrollable))
                .first;
            tester.state<ScrollableState>(list).position.jumpTo(0);
            await tester.pumpAndSettle();
            final summary = find.byType(BuildingReliabilitySummary);
            await reveal(summary);
            final fact = tester.widget<BuildingReliabilitySummary>(summary)
                .fields.singleWhere((field) => field.field == 'years').fact;
            expect(fact.conflict, isTrue);
            expect(fact.value, '1925');
            expect(
              fact.sources.map((s) => s.value),
              containsAll(['1920', '1925']),
            );
            await tester.tap(find.byKey(const ValueKey('building-reliability-summary')));
            await tester.pumpAndSettle();
            final year = find.byKey(const ValueKey('reliability-field-years'));
            await tester.ensureVisible(year);
            await tester.tap(year);
            await tester.pumpAndSettle();
            expect(find.text('1920'), findsWidgets);
            Navigator.of(tester.element(find.text('1920').last)).pop();
            await tester.pumpAndSettle();
            Navigator.of(tester.element(year)).pop();
            await tester.pumpAndSettle();
            await reveal(find.byType(MoscowResearchPanel));
            expect(find.text('Поиск сведений'), findsNothing);
            expect(posted, 1);
            expect(calls.where((r) => r.method == 'POST'), hasLength(1));
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            calls.add(r);
            final path = r.url.path;
            if (path == '/v1/cities') return fixture.jsonResponse(_catalog());
            if (path == '/v1/city/houses')
              return fixture.jsonResponse({
                'houses': [_house()],
                'total': 1,
              });
            if (path == '/v1/research/quota')
              return fixture.jsonResponse(
                _quota(remaining: posted == 0 ? 2 : 1),
              );
            if (path == '/v1/feature/${fixture.id('msk')}/research/traces')
              return fixture.jsonResponse({'runs': [], 'total': 0});
            if (path == '/v1/feature/${fixture.id('msk')}')
              return fixture.jsonResponse(
                _detail(status, eligible: posted == 0),
              );
            if (path == '/v1/feature/${fixture.id('msk')}/research') {
              expect(r.method, 'POST');
              expect(r.url.queryParameters, {
                'city': 'msk',
                'algorithm': 'managed',
                'accuracy': 'strict',
              });
              posted++;
              status = 'researching';
              return fixture.jsonResponse(
                _detail(status, eligible: false),
                202,
              );
            }
            return http.Response('', 404);
          }),
        );
      },
    );
  }
  testWidgets(
    'Lost Moscow POST response permits read-only status check, not duplicate search',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.animations': false,
        'location.city': 'msk',
        'location.cities': json.encode(_catalog()),
        'account.session': 'owner',
      });
      var posted = 0;
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await launch(tester, width: 390, loadCities: true);
          await tester.tap(find.text('Parity msk').first);
          await tester.pumpAndSettle();
          final start = find.text('Поиск сведений');
          if (start.evaluate().isEmpty)
            await tester.scrollUntilVisible(
              start,
              180,
              scrollable: find.byType(Scrollable).first,
            );
          await tester.ensureVisible(start);
          await tester.pumpAndSettle();
          await tester.tap(start);
          await tester.pumpAndSettle();
          expect(posted, 1);
          expect(find.text('Запуск не подтверждён'), findsOneWidget);
          final check = find.text('Проверить состояние поиска');
          await tester.ensureVisible(check);
          await tester.pumpAndSettle();
          await tester.tap(check);
          await tester.pumpAndSettle();
          expect(posted, 1);
          expect(calls.where((r) => r.method == 'POST'), hasLength(1));
          expect(find.text('Поиск сведений'), findsNothing);
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == '/v1/cities')
            return fixture.jsonResponse(_catalog());
          if (r.url.path == '/v1/city/houses')
            return fixture.jsonResponse({
              'houses': [_house()],
              'total': 1,
            });
          if (r.url.path == '/v1/research/quota')
            return fixture.jsonResponse(_quota(remaining: posted == 0 ? 2 : 1));
          if (r.url.path == '/v1/feature/${fixture.id('msk')}/research/traces')
            return fixture.jsonResponse({'runs': [], 'total': 0});
          if (r.url.path == '/v1/feature/${fixture.id('msk')}/research') {
            posted++;
            throw http.ClientException('lost response');
          }
          if (r.url.path == '/v1/feature/${fixture.id('msk')}')
            return fixture.jsonResponse(
              posted == 0
                  ? _detail('known')
                  : {
                      ..._detail('partial', eligible: false),
                      'reason': 'moscow_pilot_already_used',
                    },
            );
          return http.Response('', 404);
        }),
      );
    },
  );
  for (final mode in [
    'paid',
    'free',
    'cooldown',
    'failed',
    'busy',
    'visitor',
    'budget',
    'not_advertised',
  ]) {
    testWidgets(
      'Moscow photo discovery $mode stays explicit and free path separate',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.animations': false,
          'location.city': 'msk',
          'location.cities': json.encode(_catalog()),
          'account.session': mode == 'visitor' ? 'visitor' : 'owner',
        });
        final calls = <http.Request>[];
        var photoRequested = false;
        final cityList = {
          'cities': [
            for (final city in _catalog()['cities'])
              {
                ...city as Map,
                if (city['id'] == 'msk') 'auto_photo_enabled': true,
              },
          ],
        };
        await http.runWithClient(
          () async {
            await launch(tester, width: 390, loadCities: true);
            await tester.tap(find.text('Parity msk').first);
            await tester.pumpAndSettle();
            expect(calls.where((r) => r.method == 'POST'), isEmpty);
            expect(
              calls.where((r) => r.url.queryParameters['auto_photo'] == '1'),
              hasLength(1),
            );
            expect(
              calls
                  .where((r) => r.url.queryParameters['auto_photo'] == '1')
                  .every(
                    (r) =>
                        r.method == 'GET' &&
                        !r.url.queryParameters.containsKey('discovery'),
                  ),
              isTrue,
            );
            final paid = find.text('Поиск Яндекса');
            final free = find.text('Найти фото');
            final panel = find.byKey(const ValueKey('feature-photo-panel'));
            if (panel.evaluate().isEmpty)
              await tester.scrollUntilVisible(
                panel,
                180,
                scrollable: find.byType(Scrollable).first,
              );
            await tester.ensureVisible(panel);
            await tester.pumpAndSettle();
            if (mode == 'paid' || mode == 'free' || mode == 'cooldown') {
              expect(paid, findsOneWidget);
              if (mode == 'cooldown') {
                expect(free, findsNothing);
                expect(
                  find.textContaining('Повторная попытка после'),
                  findsOneWidget,
                );
              }
              expect(find.textContaining('0,915 ₽'), findsOneWidget);
              final button = mode == 'free' ? free : paid;
              await tester.ensureVisible(button);
              await tester.pumpAndSettle();
              await tester.tap(button);
              await tester.pumpAndSettle();
              final request = calls.where((r) => r.method == 'POST').single;
              expect(
                request.url.path,
                '/v1/feature/${fixture.id('msk')}/photo',
              );
              expect(
                request.url.queryParameters['discovery'],
                mode == 'free' ? isNull : 'yandex',
              );
            } else {
              expect(paid, findsNothing);
              expect(calls.where((r) => r.method == 'POST'), isEmpty);
            }
          },
          () => MockClient((r) async {
            calls.add(r);
            final path = r.url.path;
            if (path == '/v1/cities') return fixture.jsonResponse(cityList);
            if (path == '/v1/city/houses')
              return fixture.jsonResponse({
                'houses': [_house()],
                'total': 1,
              });
            if (path == '/v1/research/quota')
              return fixture.jsonResponse(
                _quota(
                  owner: mode != 'visitor',
                  reserved: mode == 'budget' ? 39050 : 0,
                  busy: mode == 'busy',
                ),
              );
            if (path == '/v1/feature/${fixture.id('msk')}/research/traces')
              return fixture.jsonResponse({'runs': [], 'total': 0});
            if (path == '/v1/feature/${fixture.id('msk')}')
              return fixture.jsonResponse({
                ..._detail('known'),
                'photo_status': photoRequested || mode == 'cooldown'
                    ? 'not_found'
                    : mode == 'failed'
                    ? 'failed'
                    : 'not_tried',
                if (mode == 'cooldown' || mode == 'failed')
                  'photo_retry_at': '2026-12-30T18:45:00Z',
                if (mode == 'cooldown')
                  'photo_reason': 'no_matching_licensed_photo',
                'photo_search_available':
                    !photoRequested && mode != 'cooldown' && mode != 'failed',
                'yandex_photo_search_available':
                    mode != 'not_advertised' && !photoRequested,
              });
            if (path == '/v1/feature/${fixture.id('msk')}/photo') {
              photoRequested = true;
              return fixture.jsonResponse({
                ..._detail('known'),
                'photo_status': 'not_found',
                'photo_search_available': false,
                'yandex_photo_search_available': false,
              });
            }
            return http.Response('', 404);
          }),
        );
      },
    );
  }

  for (final mode in [
    'visitor',
    'disabled',
    'exhausted',
    'nonpilot',
    'budget',
  ]) {
    testWidgets('$mode: no Moscow managed action, no automatic POST', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'appearance.animations': false,
        'location.city': 'msk',
        'location.cities': json.encode(_catalog(enabled: mode != 'disabled')),
        'account.session': mode == 'visitor' ? 'visitor' : 'owner',
      });
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await launch(tester, width: 390, loadCities: true);
          await tester.tap(find.text('Parity msk').first);
          await tester.pumpAndSettle();
          expect(find.text('Поиск сведений'), findsNothing);
          if (mode == 'disabled') {
            expect(find.byType(MoscowResearchPanel), findsNothing);
            expect(
              calls.where((r) => r.url.path == '/v1/research/quota'),
              isEmpty,
            );
          } else {
            // The paid pilot is nobody's business but the owner's.
            expect(
              find.byType(MoscowResearchPanel),
              mode == 'visitor' ? findsNothing : findsOneWidget,
            );
          }
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == '/v1/cities')
            return fixture.jsonResponse(_catalog(enabled: mode != 'disabled'));
          if (r.url.path == '/v1/city/houses')
            return fixture.jsonResponse({
              'houses': [_house()],
              'total': 1,
            });
          if (r.url.path == '/v1/research/quota')
            return fixture.jsonResponse(
              _quota(
                owner: mode != 'visitor',
                remaining: mode == 'exhausted' ? 0 : 2,
                reserved: mode == 'budget' ? 38000 : 0,
              ),
            );
          if (r.url.path == '/v1/feature/${fixture.id('msk')}')
            return fixture.jsonResponse({
              ..._detail('known', eligible: mode != 'nonpilot'),
              if (mode == 'nonpilot') 'reason': 'moscow_not_in_pilot',
            });
          return http.Response('', 404);
        }),
      );
    });
  }
}
