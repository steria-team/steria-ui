import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:flutter_test/flutter_test.dart';
import 'settings_navigation.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/map/night_pilot.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/house/building_fact.dart';
import 'package:steriaf/ui/widgets/night_pilot_panel.dart';
import 'package:steriaf/ui/widgets/night_batch_sheet.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';

import 'building_detail_navigation.dart';
import 'launch.dart';
import 'metropolises_test.dart' as fixture;
import 'city_photo_parity_test.dart' as photo;

Map<String, dynamic> quota(
  String city, {
  bool enabled = true,
  bool busy = false,
  int reserved = 0,
  bool used = false,
}) => {
  'enabled': enabled,
  'busy': busy,
  'deadline': DateTime.now()
      .add(const Duration(hours: 2))
      .toUtc()
      .toIso8601String(),
  'search_reserved_milli_rub': reserved,
  'search_limit_milli_rub': 480000,
  'drawing_reserved_milli_rub': 5000,
  'drawing_limit_milli_rub': 120000,
  'cohort': ['$city/${fixture.id(city)}'],
  'attempts': {
    if (used)
      '$city/${fixture.id(city)}/expanded': {'status': 'interrupted_unknown'},
  },
};
Map<String, dynamic> catalog() => {
  'cities': [
    for (final city in photo.catalog()['cities'])
      {...city as Map, if (city['id'] == 'msk') 'research_enabled': true},
  ],
};
Map<String, dynamic> ordinaryQuota() => {
  'enabled': true,
  'unlimited': true,
  'busy': false,
  'reset_at': '2026-12-31T00:00:00Z',
  'moscow_managed_retrieval_available': false,
  'managed_retrieval_available': false,
};

void main() {
  for (final (session, status) in [
    (null, 403),
    ('guest', 403),
    ('owner', 200),
  ]) {
    testWidgets('owner pilot settings gate: $session $status', (tester) async {
      SharedPreferences.setMockInitialValues({
        if (session != null) 'account.session': session,
      });
      final account = await AccountCubit.load();
      addTearDown(account.close);
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            BlocProvider.value(
              value: account,
              child: const MaterialApp(
                home: Scaffold(body: OwnerPilotSettings()),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final entry = find.text('Исследовательский пилот');
          expect(entry, status == 200 ? findsOneWidget : findsNothing);
          expect(calls.length, session == null ? 0 : 1);
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
          if (session == 'owner') {
            await account.signOut();
            await tester.pumpAndSettle();
            expect(entry, findsNothing);
          }
        },
        () => MockClient((r) async {
          calls.add(r);
          expect(r.url.path, '/v1/research/night');
          return status == 200
              ? fixture.jsonResponse(quota('msk'))
              : http.Response('', status);
        }),
      );
    });
  }

  test('night ledger gate covers budget, mode, exact cohort, duplicate uncertain attempt, stop and deadline', () {
    final good = NightPilotQuota.tryParse(quota('msk'))!;
    expect(good.canResearch('msk', fixture.id('msk'), 'expanded'), isTrue);
    expect(good.canResearch('samui', fixture.id('msk'), 'expanded'), isFalse);
    expect(good.canResearch('msk', fixture.id('msk'), 'unknown'), isFalse);
    for (final raw in [
      quota('msk', enabled: false),
      quota('msk', busy: true),
      quota('msk', reserved: 477000),
      quota('msk', used: true),
      {...quota('msk'), 'stopped_reason': 'stopped'},
      {...quota('msk'), 'deadline': '2020-01-01T00:00:00Z'},
    ]) {
      expect(
        NightPilotQuota.tryParse(raw)!
            .canResearch('msk', fixture.id('msk'), 'expanded'),
        isFalse,
      );
    }
    expect(
      NightPilotQuota.tryParse({
        ...quota('msk'),
        'search_limit_milli_rub': 999999,
      }),
      isNull,
    );
    final snippet = {
      'value': 'Музей',
      'confidence': 'verified',
      'sources': [
        {
          'value': 'Музей',
          'confidence': 'verified',
          'precision': 'search_snippet_title',
          'source': {
            'url': 'https://example.org/page',
            'match': 'yandex_search_snippet',
          },
        },
      ],
    };
    final parsed = BuildingFact.fromJson(snippet);
    expect(parsed.confidence, BuildingFactConfidence.aiFound);
    expect(parsed.searchSnippet, isTrue);
    expect(
      BuildingFact.fromJson({...snippet, 'confidence': 'unknown'}).value,
      isNull,
    );
  });

  test('night mode requires explicit authorized POST, never a GET or classic route', () async {
    final calls = <http.Request>[];
    await http.runWithClient(
      () async {
        final repo = CityFeatureRepository();
        await expectLater(
          repo.detail(
            'msk',
            fixture.id('msk'),
            night: true,
            accuracy: 'balanced',
          ),
          throwsFormatException,
        );
        await expectLater(
          repo.detail(
            'msk',
            fixture.id('msk'),
            session: 'owner',
            night: true,
            accuracy: 'expanded',
          ),
          throwsFormatException,
        );
        expect(calls, isEmpty);
        for (final city in ['msk', 'samui']) {
          await repo.detail(
            city,
            fixture.id(city),
            session: 'owner',
            accuracy: 'expanded',
            night: true,
            moscowManaged: city == 'msk',
          );
          expect(calls.last.method, 'POST');
          expect(calls.last.url.queryParameters, {
            'city': city,
            'algorithm': 'managed',
            'accuracy': 'expanded',
            'night': '1',
          });
        }
      },
      () => MockClient((r) async {
        calls.add(r);
        return fixture.jsonResponse(
          fixture.detail(r.url.queryParameters['city']!),
        );
      }),
    );
  });

  for (final (city, design, width) in [
    ('msk', 'glass', 320.0),
    ('samui', 'classic', 390.0),
  ]) {
    testWidgets(
      '$city $design: real card night mode is explicit and shows reservation not spend',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'location.city': city,
          'location.cities': json.encode(catalog()),
          'location.hidden_treasures_beta': true,
          'location.research_accuracy': 'expanded',
          'account.session': 'owner',
        });
        final requests = <http.Request>[];
        var used = false;
        await http.runWithClient(
          () async {
            await launch(tester, width: width, loadCities: true);
            await tester.tap(find.text('Parity $city').first);
            await tester.pumpAndSettle();
            await openBuildingSupplement(tester);
            final panel = find.byType(NightPilotPanel);
            await tester.scrollUntilVisible(
              panel,
              180,
              scrollable: buildingDetailScrollable(),
            );
            await tester.pumpAndSettle();
            expect(panel, findsOneWidget);
            expect(
              find.text('Это резервы, не фактические расходы.'),
              findsNothing,
            );
            expect(requests.where((r) => r.method == 'POST'), isEmpty);
            final action = find.text(
              'Поиск Яндекса · Расширенная (резерв 4 ₽)',
            );
            await tester.ensureVisible(action);
            await tester.pumpAndSettle();
            expect(requests.where((r) => r.method == 'POST'), isEmpty);
            await tester.tap(action);
            await tester.pumpAndSettle();
            expect(requests.where((r) => r.method == 'POST'), hasLength(1));
            expect(find.byType(ResearchDesk), findsOneWidget);
            expect(find.text('Читаю источники'), findsOneWidget);
            expect(action, findsNothing);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            requests.add(r);
            if (r.url.path == '/v1/cities')
              return fixture.jsonResponse(catalog());
            if (r.url.path == '/v1/city/houses')
              return fixture.jsonResponse({
                'houses': [photo.house(city)],
                'total': 1,
              });
            if (r.url.path == '/v1/research/quota')
              return fixture.jsonResponse(ordinaryQuota());
            if (r.url.path == '/v1/research/night')
              return fixture.jsonResponse(
                quota(city, used: used, reserved: used ? 4000 : 0),
              );
            if (r.url.path == '/v1/feature/${fixture.id(city)}')
              return fixture.jsonResponse({
                ...fixture.detail(city),
                'house': photo.house(city),
                if (used) ...{
                  'status': 'researching',
                  'stage': 'reading_sources',
                  'research_algorithm': 'managed',
                  'research_scope': 'building',
                  'research_accuracy': 'expanded',
                },
              });
            if (r.url.path == '/v1/feature/${fixture.id(city)}/research') {
              expect(r.method, 'POST');
              expect(r.url.queryParameters, {
                'city': city,
                'night': '1',
                'algorithm': 'managed',
                'accuracy': 'expanded',
              });
              used = true;
              return fixture.jsonResponse({
                ...fixture.detail(city),
                'house': photo.house(city),
                'status': 'researching',
                'stage': 'reading_sources',
                'research_algorithm': 'managed',
                'research_scope': 'building',
                'research_accuracy': 'expanded',
              }, 202);
            }
            return http.Response('', 404);
          }),
        );
      },
    );
  }
  test('batch request rejects excessive, duplicate or unreserved ineligible inputs before POST', () async {
    final cohort = [for (var i = 1; i <= 6; i++) 'msk/msk-osm-way-$i'];
    final status = NightPilotQuota.tryParse({
      ...quota('msk'),
      'cohort': cohort,
    })!;
    final calls = <http.Request>[];
    await http.runWithClient(
      () async {
        await expectLater(
          startNightBatch('owner', status, cohort.toSet(), 'strict'),
          throwsFormatException,
        );
        await expectLater(
          startNightBatch('owner', status, {'samui/samui-osm-way-1'}, 'strict'),
          throwsFormatException,
        );
        expect(calls, isEmpty);
        final result = await startNightBatch('owner', status, {
          cohort[0],
          cohort[1],
        }, 'balanced');
        expect(result.status, 202);
        expect(result.accepted, isTrue);
        expect(json.decode(calls.single.body), {
          'items': [
            {'city': 'msk', 'feature_id': 'msk-osm-way-1', 'kind': 'balanced'},
            {'city': 'msk', 'feature_id': 'msk-osm-way-2', 'kind': 'balanced'},
          ],
        });
      },
      () => MockClient((r) async {
        calls.add(r);
        return fixture.jsonResponse({
          ...quota('msk'),
          'cohort': cohort,
          'batch': {
            'status': 'running',
            'current': 0,
            'items': [{}, {}],
          },
        }, 202);
      }),
    );
  });

  testWidgets(
    'owner selects two exact cohort buildings, confirms once, status is read-only',
    (tester) async {
      const city = 'msk';
      final feature = fixture.id(city);
      final second = 'msk-osm-way-43';
      final cohort = ['$city/$feature', '$city/$second'];
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'glass',
        'appearance.animations': false,
        'location.city': city,
        'location.cities': json.encode(catalog()),
        'location.hidden_treasures_beta': true,
        'location.research_accuracy': 'balanced',
        'account.session': 'owner',
      });
      final requests = <http.Request>[];
      var started = false;
      Map<String, dynamic> ledger() => {
        ...quota(city, busy: started, reserved: started ? 8000 : 0),
        'cohort': cohort,
        if (started)
          'batch': {
            'status': 'running',
            'current': 0,
            'items': [{}, {}],
          },
      };
      await http.runWithClient(
        () async {
          await launch(tester, width: 320, loadCities: true);
          await _openOwnerPilot(tester);
          final open = find.text('Выбрать пакет до 5 объектов');
          await tester.scrollUntilVisible(
            open,
            180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(open);
          await tester.pumpAndSettle();
          await tester.tap(open);
          await tester.pumpAndSettle();
          expect(find.byType(NightBatchSheet), findsOneWidget);
          expect(requests.where((r) => r.method == 'POST'), isEmpty);
          for (final key in cohort) {
            final row = find.byKey(ValueKey('night-batch-$key'));
            if (row.evaluate().isEmpty) {
              final scroll = find.descendant(
                of: find.byType(NightBatchSheet),
                matching: find.byType(Scrollable),
              );
              await tester.scrollUntilVisible(
                row,
                80,
                scrollable: scroll.first,
              );
            }
            await tester.ensureVisible(row);
            await tester.tap(row);
            await tester.pumpAndSettle();
          }
          final start = find.byKey(const ValueKey('night-batch-start'));
          expect(find.text('Выбрано: 2/5 · резерв 8 ₽'), findsOneWidget);
          expect(start, findsOneWidget);
          expect(requests.where((r) => r.method == 'POST'), isEmpty);
          await tester.tap(start);
          await tester.pumpAndSettle();
          expect(
            find.text('Пакет принят. Карточку можно закрыть.'),
            findsOneWidget,
          );
          expect(find.byType(ResearchDesk), findsOneWidget);
          expect(start, findsNothing);
          expect(requests.where((r) => r.method == 'POST'), hasLength(1));
          await tester.pump(const Duration(seconds: 3));
          await tester.pumpAndSettle();
          expect(requests.where((r) => r.method == 'POST'), hasLength(1));
          expect(tester.takeException(), isNull);
          Navigator.of(tester.element(find.byType(NightBatchSheet))).pop();
          await tester.pumpAndSettle();
        },
        () => MockClient((r) async {
          requests.add(r);
          if (r.url.path == '/v1/cities')
            return fixture.jsonResponse(catalog());
          if (r.url.path == '/v1/city/houses')
            return fixture.jsonResponse({
              'houses': [photo.house(city)],
              'total': 1,
            });
          if (r.url.path == '/v1/research/quota')
            return fixture.jsonResponse(ordinaryQuota());
          if (r.url.path == '/v1/research/night')
            return fixture.jsonResponse(ledger());
          if (r.url.path == '/v1/research/night/batch') {
            expect(r.method, 'POST');
            expect(json.decode(r.body), {
              'items': [
                {'city': city, 'feature_id': feature, 'kind': 'balanced'},
                {'city': city, 'feature_id': second, 'kind': 'balanced'},
              ],
            });
            started = true;
            return fixture.jsonResponse(ledger(), 202);
          }
          if (r.url.path == '/v1/feature/$feature')
            return fixture.jsonResponse({
              ...fixture.detail(city),
              'house': photo.house(city),
            });
          if (r.url.path == '/v1/feature/$second')
            return fixture.jsonResponse({
              ...fixture.detail(city),
              'id': second,
              'name': 'Second Building',
              'house': photo.house(city, id: second),
            });
          return http.Response('', 404);
        }),
      );
    },
  );
  test('night terminal reasons are explicit and untrusted payload is never exposed', () {
    for (final (code, phrase) in [
      ('provider_or_storage_failure', 'ошибки поставщика или сохранения'),
      ('interrupted_unknown', 'исход последней попытки неизвестен'),
      ('invalid_night_ledger', 'журнал резервов не прошёл проверку'),
      ('night_deadline', 'Срок пилота закончился'),
      ('storage_failure', 'ошибки сохранения'),
    ]) {
      final parsed = NightPilotQuota.tryParse({
        ...quota('msk', enabled: false),
        'stopped_reason': code,
      })!;
      expect(parsed.stoppedReason, code);
      expect(nightStopMessage(parsed.stoppedReason), contains(phrase));
      expect(parsed.canResearch('msk', fixture.id('msk'), 'expanded'), isFalse);
    }
    final bad = NightPilotQuota.tryParse({
      ...quota('msk'),
      'stopped_reason': 'private secret raw provider error',
    })!;
    expect(bad.stoppedReason, 'stopped');
    expect(
      nightStopMessage(bad.stoppedReason),
      isNot(contains('private secret')),
    );
    expect(bad.canResearch('msk', fixture.id('msk'), 'expanded'), isFalse);
  });
  for (final (design, width) in [('glass', 320.0), ('classic', 390.0)]) {
    testWidgets(
      '$design: actual stopped pilot explains provider/storage failure and unstarted items, GET only',
      (tester) async {
        const city = 'samui';
        final feature = fixture.id(city), second = 'samui-osm-way-43';
        final terminal = {
          ...quota(city, enabled: false, reserved: 10000),
          'stopped_reason': 'provider_or_storage_failure',
          'cohort': ['$city/$feature', '$city/$second'],
          'batch': {
            'status': 'stopped',
            'reason': 'night_attempt_failed',
            'current': 0,
            'items': [
              {
                'city': city,
                'feature_id': feature,
                'kind': 'expanded',
                'status': 'failed',
                'reason': 'provider_or_storage_failure',
              },
              {
                'city': city,
                'feature_id': second,
                'kind': 'balanced',
                'status': 'pending',
                'reason': 'private provider payload',
              },
            ],
          },
        };
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'location.city': city,
          'location.cities': json.encode(catalog()),
          'location.hidden_treasures_beta': true,
          'account.session': 'owner',
        });
        final calls = <http.Request>[];
        const explanation =
            'Пилот остановлен после ошибки поставщика или сохранения; повторные запросы не выполняются.';
        await http.runWithClient(
          () async {
            await launch(tester, width: width, loadCities: true);
            await _openOwnerPilot(tester);
            expect(find.text(explanation), findsOneWidget);
            expect(find.text('Пакет остановлен'), findsOneWidget);
            expect(find.text('Не запущен'), findsOneWidget);
            expect(
              find.text('Ошибка поставщика или сохранения'),
              findsOneWidget,
            );
            expect(
              find.textContaining('private provider payload'),
              findsNothing,
            );
            expect(find.text('Выбрать пакет до 5 объектов'), findsNothing);
            expect(find.textContaining('Поиск Яндекса ·'), findsNothing);
            final open = find.text('Состояние завершённого пакета');
            await tester.ensureVisible(open);
            await tester.pumpAndSettle();
            await tester.tap(open);
            await tester.pumpAndSettle();
            final sheet = find.byType(NightBatchSheet);
            expect(sheet, findsOneWidget);
            expect(
              find.descendant(of: sheet, matching: find.text(explanation)),
              findsOneWidget,
            );
            expect(
              find.descendant(of: sheet, matching: find.text('Не запущен')),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('night-batch-start')),
              findsNothing,
            );
            final check = find.descendant(
              of: sheet,
              matching: find.text('Проверить состояние'),
            );
            await tester.ensureVisible(check);
            await tester.pumpAndSettle();
            await tester.tap(check);
            await tester.pumpAndSettle();
            expect(calls.where((r) => r.method == 'POST'), isEmpty);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            calls.add(r);
            if (r.url.path == '/v1/cities')
              return fixture.jsonResponse(catalog());
            if (r.url.path == '/v1/city/houses')
              return fixture.jsonResponse({
                'houses': [photo.house(city)],
                'total': 1,
              });
            if (r.url.path == '/v1/feature/$feature')
              return fixture.jsonResponse({
                ...fixture.detail(city),
                'house': photo.house(city),
              });
            if (r.url.path == '/v1/research/quota')
              return fixture.jsonResponse(ordinaryQuota());
            if (r.url.path == '/v1/research/night')
              return fixture.jsonResponse(terminal);
            return http.Response('', 404);
          }),
        );
      },
    );
  }
}

Future<void> _openOwnerPilot(WidgetTester tester) async {
  await tester.tap(find.text('Настройки').last);
  await tester.pumpAndSettle();
  await openCompactSettingsSection(tester, 'experiments');
  final entry = find.text('Исследовательский пилот');
  await tester.scrollUntilVisible(
    entry,
    160,
    scrollable: find.byType(Scrollable).hitTestable().first,
  );
  await tester.ensureVisible(entry);
  await tester.pumpAndSettle();
  await tester.tap(entry);
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('night-pilot-panel')), findsOneWidget);
}
