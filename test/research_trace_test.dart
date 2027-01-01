import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/map/research_trace.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/research/research_trace_page.dart';

import 'launch.dart';
import 'metropolises_test.dart' as metro;
import 'city_photo_parity_test.dart' as metroPhoto;

const feature = 'samui-osm-way-115';
const city = 'samui';
const title = 'Fixture Hotel';
const listPath = '/v1/feature/$feature/research/traces';
const featurePath = '/v1/feature/$feature';
const raw = '{"purpose":"Hotel","construction_year":"1982"}';
const _samui = {
  'id': city,
  'name': 'Самуи',
  'lat': 9.512,
  'lon': 100.005,
  'zoom': 12,
  'bounds': [99.89, 9.4, 100.13, 9.62],
  'footprints': true,
};
final catalog = {
  'cities': [City.spb.toJson(), _samui],
};
const house = {
  'city_id': city,
  'feature_id': feature,
  'r_name': title,
  'r_adress': 'Fixture address',
  'lat': 9.45,
  'lon': 100.04,
};
const source = {
  'url': 'https://example.org/verified',
  'title': 'Original evidence',
};
Map<String, dynamic> summary({
  String id = 'run-new',
  String status = 'partial',
}) => {
  'run_id': id,
  'feature_id': feature,
  'city': city,
  'status': status,
  'algorithm_version': 'research-v3',
  'started_at': '2026-12-30T12:00:00Z',
  if (status != 'researching') 'finished_at': '2026-12-30T12:00:04Z',
  if (status != 'researching') 'duration_ms': 4000,
  'stage': status == 'researching' ? 'checking_sources' : 'done',
};
Map<String, dynamic> trace({
  String id = 'run-new',
  String status = 'partial',
  String rawStatus = 'sanitized_projection',
}) => {
  ...summary(id: id, status: status),
  'events': [
    {
      'stage': 'identification',
      'status': 'started',
      'at': '2026-12-30T12:00:00Z',
      'elapsed_ms': 0,
    },
    {
      'stage': 'checking_sources',
      'status': 'started',
      'at': '2026-12-30T12:00:02Z',
      'elapsed_ms': 2000,
    },
    if (status != 'researching')
      {'stage': 'done', 'status': 'completed', 'elapsed_ms': 4000},
  ],
  'research_algorithm': 'managed',
  'research_accuracy': 'expanded',
  'research_scope': 'site',
  'saved_site_facts': {
    'purpose': {
      'value': 'Fixture Site Purpose',
      'source': source,
      'confidence': 'ai_found',
      'verified': false,
    },
    'year': {
      'value': '1812',
      'source': source,
      'confidence': 'verified',
      'verified': true,
    },
  },
  'retrieval': [
    {
      'language': 'en',
      'query': 'Bonny Hotel Koh Samui',
      'duration_ms': 1200,
      'status': 'completed',
      'results': [
        {
          'url': 'https://example.org/hotel?token=PRIVATE_TRACE_SECRET',
          'decision': 'selected',
          'reason': 'source_evidence_selected',
          'duration_ms': 300,
        },
        {
          'url': 'https://example.org/other',
          'decision': 'discovery_only',
          'reason': 'source_not_approved',
        },
        {
          'url': 'https://user:password@example.org/raw',
          'decision': 'rejected',
          'reason': 'source_policy_denied',
        },
      ],
    },
    {
      'language': 'th',
      'query': 'โรงแรม สมุย',
      'status': 'failed',
      'reason': 'provider_auth',
      'http_status': 200,
      'search_xml_code': 42,
      'provider_code': 'permission_denied',
    },
  ],
  'raw_status': rawStatus,
  'raw_ai_answer': raw,
  'raw_truncated': true,
  'facts': [
    {
      'field': 'year',
      'value': '1982',
      'source_url': 'https://example.org/verified',
      'decision': 'verified',
      'reason': 'accepted_verified',
      'confidence': 'verified',
    },
    {
      'field': 'name',
      'value': 'Bonny Hotel',
      'source_url': 'https://example.org/verified',
      'decision': 'accepted',
      'reason': 'normalized_lodging_name',
      'confidence': 'ai_found',
    },
    {
      'field': 'purpose',
      'value': 'Гостиница',
      'source_url': 'https://example.org/verified',
      'decision': 'accepted',
      'reason': 'normalized_lodging_purpose',
      'confidence': 'ai_found',
    },
    {
      'field': 'architect',
      'value': 'Rejected candidate',
      'source_url': 'https://example.org/other',
      'decision': 'rejected',
      'reason': 'source_identity_mismatch',
      'strict_reason': 'identity_mismatch',
    },
  ],
  'photos': [
    {
      'page': 'https://commons.wikimedia.org/wiki/File:Fixture.jpg',
      'license': 'CC BY-SA 4.0',
      'decision': 'accepted',
      'reason': 'nearest_licensed_match',
      'distance_m': 30,
    },
    {
      'page': 'https://commons.wikimedia.org/wiki/File:Other.jpg',
      'license': 'restricted',
      'decision': 'rejected',
      'reason': 'license_not_permissive',
    },
  ],
  'saved_facts': {
    'year': {
      'value': '1982',
      'source': source,
      'confidence': 'verified',
      'verified': true,
      'checked_at': '2026-12-30T12:00:03Z',
      'evidence': 'Construction evidence',
    },
  },
  'errors': [
    {
      'stage': 'photos',
      'code': 'photo_lookup_failed',
      'at': '2026-12-30T12:00:04Z',
    },
  ],
  'photo_status': 'ready',
  'authorization': 'MUST NEVER DISPLAY',
};
http.Response jsonResponse(Object data, [int code = 200]) =>
    http.Response.bytes(
      utf8.encode(json.encode(data)),
      code,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, Object> prefs(
  String? session, {
  String design = 'glass',
  bool motion = false,
  bool dark = false,
}) => {
  'location.cities': json.encode(catalog),
  'location.city': city,
  'appearance.design': design,
  'appearance.animations': motion,
  if (session != null) 'account.session': session,
  if (dark) 'appearance.themeMode': 'dark',
};

http.Response? common(http.Request r, {String status = 'metadata_only'}) {
  if (r.url.path == '/v1/cities') return jsonResponse(catalog);
  if (r.url.path == '/v1/city/houses')
    return jsonResponse({
      'houses': [house],
      'total': 1,
    });
  if (r.url.path == featurePath)
    return jsonResponse({
      'id': feature,
      'city': city,
      'status': status,
      'name': title,
      'address': 'Fixture address',
      'photo_status': 'not_tried',
      if (status == 'researching') 'stage': 'research',
      'house': house,
    });
  return null;
}

Finder get ownerButton => find.byKey(const ValueKey('owner-research-trace'));
Finder get page => find.byType(ResearchTracePage);

Future<void> visible(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      220,
      scrollable: find
          .descendant(of: page, matching: find.byType(Scrollable))
          .first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> openHouse(WidgetTester tester, {double width = 600}) async {
  await launch(tester, width: width, loadCities: true);
  await tester.ensureVisible(find.text(title).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(title).first);
  await tester.pumpAndSettle();
}

void main() {
  test(
    'Only sanitized answers and matching feature identities are rendered',
    () async {
      final hidden = ResearchTraceRun.fromJson(
        trace(rawStatus: 'malformed_hidden'),
      );
      expect(hidden.rawAnswer, isNull);
      expect(hidden.rawStatus, 'malformed_hidden');
      final parsed = ResearchTraceRun.fromJson(trace());
      expect(parsed.rawAnswer, raw);
      expect(parsed.rawTruncated, true);
      expect(parsed.summary.researchAccuracy, 'expanded');
      expect(parsed.summary.researchScope, 'site');
      expect(parsed.savedSiteFacts!.single.field, 'purpose');
      expect(
        parsed.retrieval.first.results.first.url.toString(),
        isNot(contains('PRIVATE_TRACE_SECRET')),
      );
      expect(parsed.retrieval.first.results.last.url, isNull);
      String link(String url) =>
          ResearchTraceRetrievalResult.fromJson({'url': url}).url.toString();
      const house =
          'https://prawdom.ru/dom.php?hm=772750_9%2F1%20%F1%F2%F0.1';
      expect(link(house), house);
      expect(link('$house&token=1'), 'https://prawdom.ru/dom.php');
      const mapHouse = 'https://www.moscowmap.ru/adress_all.asp?dom=98655';
      expect(link(mapHouse), mapHouse);
      expect(link('$mapHouse&a=1'), 'https://www.moscowmap.ru/adress_all.asp');
      expect(link('https://example.org/a?b=1#c'), 'https://example.org/a');
      expect(parsed.facts.last.decision, 'rejected');
      expect(parsed.facts.last.strictReason, 'identity_mismatch');
      expect(parsed.savedFacts!.single.evidence, 'Construction evidence');
      await http.runWithClient(
        () async {
          expect(
            await const ResearchTraceRepository().list(
              city: city,
              feature: feature,
              session: 'owner',
            ),
            isNotNull,
          );
          await expectLater(
            const ResearchTraceRepository().detail(
              city: city,
              feature: feature,
              run: 'run-new',
              session: 'owner',
            ),
            throwsFormatException,
          );
        },
        () => MockClient((r) async {
          expect(r.method, 'GET');
          expect(r.headers['Authorization'], 'Bearer owner');
          if (r.url.path == listPath)
            return jsonResponse({'runs': [], 'total': 0});
          return jsonResponse({...trace(), 'feature_id': 'wrong'});
        }),
      );
    },
  );

  for (final session in [null, 'visitor']) {
    testWidgets('Non-owner card hides trace, session=$session', (tester) async {
      SharedPreferences.setMockInitialValues(prefs(session));
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await openHouse(tester);
          expect(ownerButton, findsNothing);
          expect(
            calls.where((r) => r.url.path == listPath),
            hasLength(session == null ? 0 : 1),
          );
          expect(calls.where((r) => r.method != 'GET'), isEmpty);
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == listPath) return http.Response('', 403);
          return common(r) ?? http.Response('', 404);
        }),
      );
    });
  }

  for (final status in ['metadata_only', 'researching', 'partial']) {
    testWidgets('Owner button before/during/after: $status', (tester) async {
      SharedPreferences.setMockInitialValues(prefs('owner'));
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await openHouse(tester);
          expect(ownerButton, findsOneWidget);
          await tester.ensureVisible(ownerButton);
          await tester.tap(ownerButton);
          await tester.pumpAndSettle();
          expect(page, findsOneWidget);
          expect(
            find.textContaining('Сохранённых запусков пока нет'),
            findsOneWidget,
          );
          expect(calls.where((r) => r.method != 'GET'), isEmpty);
          expect(
            calls
                .where((r) => r.url.path == listPath)
                .every((r) => r.headers['Authorization'] == 'Bearer owner'),
            true,
          );
          await tester.pumpWidget(const SizedBox());
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == listPath)
            return jsonResponse({'runs': [], 'total': 0});
          return common(r, status: status) ?? http.Response('', 404);
        }),
      );
    });
  }

  testWidgets(
    'Owner sees exact decisions, sources, previous runs and collapsible raw answer',
    (tester) async {
      SharedPreferences.setMockInitialValues(prefs('owner'));
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await openHouse(tester);
          await tester.ensureVisible(ownerButton);
          await tester.tap(ownerButton);
          await tester.pumpAndSettle();
          expect(page, findsOneWidget);
          expect(
            find.descendant(of: page, matching: find.byType(GlassSurface)),
            findsWidgets,
          );
          expect(
            find.byKey(const ValueKey('research-run-run-new')),
            findsOneWidget,
          );
          await visible(tester, find.text('Точность проверки: Расширенная'));
          expect(find.text('Точность проверки: Расширенная'), findsOneWidget);
          await visible(tester, find.text('Управляемый поиск источников'));
          expect(find.text('Управляемый поиск источников'), findsOneWidget);
          await visible(tester, find.text('Bonny Hotel Koh Samui'));
          expect(find.text('Bonny Hotel Koh Samui'), findsOneWidget);
          await visible(
            tester,
            find.textContaining('Источник вне разрешённого списка'),
          );
          expect(
            find.textContaining('Источник вне разрешённого списка'),
            findsOneWidget,
          );
          await visible(tester, find.text('Код сервиса: permission_denied'));
          expect(find.text('Код сервиса: permission_denied'), findsOneWidget);
          expect(find.text('Код ответа поиска (XML): 42'), findsOneWidget);
          expect(
            find.text('Причина: Сервис не разрешил доступ'),
            findsOneWidget,
          );
          expect(find.textContaining('PRIVATE_TRACE_SECRET'), findsNothing);
          expect(find.textContaining('password@example'), findsNothing);
          await visible(tester, find.text('Показать исходный ответ'));
          expect(
            find.byKey(const ValueKey('research-raw-answer')),
            findsNothing,
          );
          await tester.tap(find.text('Показать исходный ответ'));
          await tester.pumpAndSettle();
          await visible(
            tester,
            find.byKey(const ValueKey('research-raw-answer')),
          );
          expect(
            tester
                .widget<SelectableText>(
                  find.byKey(const ValueKey('research-raw-answer')),
                )
                .data,
            raw,
          );
          expect(find.textContaining('MUST NEVER DISPLAY'), findsNothing);
          await visible(tester, find.text('Скрыть ответ'));
          await tester.tap(find.text('Скрыть ответ'));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('research-raw-answer')),
            findsNothing,
          );
          await visible(
            tester,
            find.textContaining('source_identity_mismatch'),
          );
          expect(
            find.textContaining('source_identity_mismatch'),
            findsOneWidget,
          );
          expect(find.text('Отклонено'), findsWidgets);
          await visible(
            tester,
            find.textContaining(
              'Название гостиницы приведено к совпадающему названию объекта',
            ),
          );
          expect(
            find.textContaining('normalized_lodging_name'),
            findsOneWidget,
          );
          await visible(
            tester,
            find.textContaining(
              'Описание проживания приведено к назначению «Гостиница»',
            ),
          );
          expect(
            find.textContaining('normalized_lodging_purpose'),
            findsOneWidget,
          );
          await visible(tester, find.textContaining('license_not_permissive'));
          expect(find.textContaining('license_not_permissive'), findsOneWidget);
          await visible(tester, find.textContaining('Construction evidence'));
          expect(find.textContaining('Construction evidence'), findsOneWidget);
          await visible(
            tester,
            find.text('Сохранённые сведения об объекте в здании'),
          );
          await visible(tester, find.text('Fixture Site Purpose'));
          expect(find.text('Fixture Site Purpose'), findsOneWidget);
          expect(find.text('1812'), findsNothing);
          await visible(tester, find.textContaining('photo_lookup_failed'));
          expect(find.textContaining('photo_lookup_failed'), findsOneWidget);
          final scroll = find
              .descendant(of: page, matching: find.byType(Scrollable))
              .first;
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('research-run-run-old')),
            -260,
            scrollable: scroll,
          );
          await tester.ensureVisible(
            find.byKey(const ValueKey('research-run-run-old')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('research-run-run-old')));
          await tester.pumpAndSettle();
          expect(
            calls.where((r) => r.url.path == '$listPath/run-old'),
            hasLength(1),
          );
          expect(calls.where((r) => r.method != 'GET'), isEmpty);
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == listPath)
            return jsonResponse({
              'runs': [summary(), summary(id: 'run-old', status: 'failed')],
              'total': 2,
            });
          if (r.url.path.startsWith('$listPath/'))
            return jsonResponse(trace(id: r.url.pathSegments.last));
          return common(r) ?? http.Response('', 404);
        }),
      );
    },
  );

  for (final statusCode in [401, 403]) {
    testWidgets('Owner route clears private data on $statusCode', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(prefs('owner', dark: true));
      var denied = false;
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await openHouse(tester, width: 390);
          await tester.ensureVisible(ownerButton);
          await tester.tap(ownerButton);
          await tester.pumpAndSettle();
          expect(page, findsOneWidget);
          expect(Theme.of(tester.element(page)).brightness, Brightness.dark);
          expect(
            find.byKey(const ValueKey('research-run-run-new')),
            findsOneWidget,
          );
          denied = true;
          await visible(tester, find.text('Обновить журнал'));
          await tester.tap(find.text('Обновить журнал'));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('research-run-run-new')),
            findsNothing,
          );
          expect(
            find.text(
              statusCode == 401
                  ? 'Сессия истекла. Войдите в аккаунт владельца.'
                  : 'Журнал доступен только владельцу.',
            ),
            findsOneWidget,
          );
          expect(calls.where((r) => r.method != 'GET'), isEmpty);
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == listPath)
            return denied
                ? http.Response('', statusCode)
                : jsonResponse({
                    'runs': [summary()],
                    'total': 1,
                  });
          if (r.url.path.startsWith('$listPath/')) return jsonResponse(trace());
          return common(r) ?? http.Response('', 404);
        }),
      );
    });
  }

  testWidgets('Active run polls until complete, then stops, never POST', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(prefs('owner'));
    var active = true;
    final calls = <http.Request>[];
    await http.runWithClient(
      () async {
        await openHouse(tester);
        await tester.ensureVisible(ownerButton);
        await tester.tap(ownerButton);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('обновляем каждые 3 секунды'),
          findsOneWidget,
        );
        final initial = calls.where((r) => r.url.path == listPath).length;
        active = false;
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(calls.where((r) => r.url.path == listPath).length, initial + 1);
        expect(find.textContaining('обновляем каждые 3 секунды'), findsNothing);
        final last = calls.length;
        await tester.pump(const Duration(seconds: 10));
        await tester.pumpAndSettle();
        expect(calls.length, last);
        expect(calls.where((r) => r.method != 'GET'), isEmpty);
      },
      () => MockClient((r) async {
        calls.add(r);
        final status = active ? 'researching' : 'partial';
        if (r.url.path == listPath)
          return jsonResponse({
            'runs': [summary(status: status)],
            'total': 1,
          });
        if (r.url.path.startsWith('$listPath/'))
          return jsonResponse(trace(status: status));
        return common(r) ?? http.Response('', 404);
      }),
    );
  });

  testWidgets('Small classic screen, old server owner fallback and no trace', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(prefs('owner', design: 'classic'));
    final calls = <http.Request>[];
    await http.runWithClient(
      () async {
        await openHouse(tester, width: 600);
        await tester.ensureVisible(ownerButton);
        await tester.tap(ownerButton);
        await tester.pumpAndSettle();
        tester.view.physicalSize = const Size(320, 560);
        await tester.pumpAndSettle();
        expect(page, findsOneWidget);
        expect(
          find.textContaining('Журнал недоступен для этого объекта'),
          findsOneWidget,
        );
        expect(find.byType(BackButton), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(page, findsNothing);
        expect(calls.where((r) => r.method != 'GET'), isEmpty);
      },
      () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == listPath) return http.Response('', 404);
        if (r.url.path == '/v1/illustrations/stats')
          return jsonResponse({
            'drawn': 0,
            'failed': 0,
            'drawn_today': 0,
            'left_today': 10,
            'per_day': 10,
            'owner': {
              'spent_usd': 0,
              'since': '2026-12-30T00:00:00Z',
              'notes': [],
            },
          });
        return common(r) ?? http.Response('', 404);
      }),
    );
  });

  testWidgets('Glass page keeps native edge swipe and stops polling on close', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(
      prefs('owner', motion: true, dark: true),
    );
    final calls = <http.Request>[];
    await http.runWithClient(
      () async {
        await openHouse(tester, width: 390);
        await tester.ensureVisible(ownerButton);
        await tester.tap(ownerButton);
        await tester.pumpAndSettle();
        expect(page, findsOneWidget);
        final drag = await tester.startGesture(const Offset(2, 270));
        await drag.moveBy(const Offset(120, 0));
        await tester.pump();
        await drag.moveBy(const Offset(230, 0));
        await tester.pump(const Duration(milliseconds: 60));
        await drag.up();
        await tester.pumpAndSettle();
        expect(page, findsNothing);
        final n = calls.where((r) => r.url.path.startsWith(listPath)).length;
        await tester.pump(const Duration(seconds: 10));
        await tester.pumpAndSettle();
        expect(calls.where((r) => r.url.path.startsWith(listPath)).length, n);
        expect(calls.where((r) => r.method != 'GET'), isEmpty);
      },
      () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == listPath)
          return jsonResponse({
            'runs': [summary(status: 'researching')],
            'total': 1,
          });
        if (r.url.path.startsWith('$listPath/'))
          return jsonResponse(trace(status: 'researching'));
        return common(r) ?? http.Response('', 404);
      }),
    );
  });

  testWidgets(
    'Signing out clears details and ignores a delayed owner response',
    (tester) async {
      SharedPreferences.setMockInitialValues(prefs('owner'));
      final pending = Completer<http.Response>();
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await openHouse(tester);
          await tester.ensureVisible(ownerButton);
          await tester.tap(ownerButton);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));
          expect(page, findsOneWidget);
          expect(
            calls.where((r) => r.url.path == '$listPath/run-new'),
            hasLength(1),
          );
          await tester.element(page).read<AccountCubit>().signOut();
          await tester.pumpAndSettle();
          expect(find.text('Войдите в аккаунт владельца.'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('research-run-run-new')),
            findsNothing,
          );
          pending.complete(jsonResponse(trace()));
          await tester.pumpAndSettle();
          expect(find.textContaining('Rejected candidate'), findsNothing);
          expect(
            find.byKey(const ValueKey('research-raw-answer')),
            findsNothing,
          );
          expect(calls.where((r) => r.method != 'GET'), isEmpty);
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == listPath)
            return jsonResponse({
              'runs': [summary()],
              'total': 1,
            });
          if (r.url.path == '$listPath/run-new') return pending.future;
          return common(r) ?? http.Response('', 404);
        }),
      );
    },
  );

  testWidgets('Previous runs pagination does not request research', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(prefs('owner'));
    final calls = <http.Request>[];
    await http.runWithClient(
      () async {
        await openHouse(tester);
        await tester.ensureVisible(ownerButton);
        await tester.tap(ownerButton);
        await tester.pumpAndSettle();
        await visible(tester, find.text('Предыдущие запуски'));
        await tester.tap(find.text('Предыдущие запуски'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('research-run-run-old')),
          findsOneWidget,
        );
        expect(
          calls.where((r) => r.url.queryParameters['offset'] == '1'),
          hasLength(1),
        );
        expect(calls.where((r) => r.method != 'GET'), isEmpty);
      },
      () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == listPath) {
          if (r.url.queryParameters['offset'] == '1')
            return jsonResponse({
              'runs': [summary(id: 'run-old', status: 'failed')],
              'total': 2,
            });
          return jsonResponse({
            'runs': [summary()],
            'total': 2,
            'next_offset': 1,
          });
        }
        if (r.url.path.startsWith('$listPath/'))
          return jsonResponse(trace(id: r.url.pathSegments.last));
        return common(r) ?? http.Response('', 404);
      }),
    );
  });

  testWidgets('Owner check waits for a verified Samui photo flight to finish', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(prefs('owner', motion: true));
    final calls = <http.Request>[];
    final photoHouse = {
      ...house,
      'photo': {
        'url': '/v1/photo/samui-9244d94bc69cc439',
        'page': 'https://commons.wikimedia.org/wiki/File:Fixture.jpg',
        'author': 'Fixture photographer',
        'license': 'CC BY-SA 4.0',
      },
    };
    await http.runWithClient(
      () async {
        await launch(tester, width: 600, loadCities: true);
        await tester.ensureVisible(find.text(title).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text(title).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.byKey(const ValueKey('house-morph-photo-flight')),
          findsOneWidget,
        );
        expect(calls.where((r) => r.url.path == listPath), isEmpty);
        await tester.pumpAndSettle();
        expect(ownerButton, findsOneWidget);
        expect(calls.where((r) => r.url.path == listPath), hasLength(1));
        expect(calls.where((r) => r.method != 'GET'), isEmpty);
      },
      () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == listPath)
          return jsonResponse({'runs': [], 'total': 0});
        if (r.url.path == '/v1/city/houses')
          return jsonResponse({
            'houses': [photoHouse],
            'total': 1,
          });
        if (r.url.path == featurePath)
          return jsonResponse({
            'id': feature,
            'city': city,
            'status': 'partial',
            'name': title,
            'house': photoHouse,
            'photo_status': 'ready',
          });
        return common(r) ?? http.Response('', 404);
      }),
    );
  });
  test('refusal subtypes and redacted origins are typed, old traces remain compatible', () {
    Map<String, dynamic> error(
      String cause, {
      int http = 200,
      String provider = 'content_filter',
      String operation = 'chat',
    }) => {
      'stage': 'extracting',
      'code': 'refused',
      'http_status': http,
      'provider_code': provider,
      'operation': operation,
      'refusal_cause': cause,
    };
    for (final (cause, http, provider) in [
      ('message_refusal', 200, 'content_filter'),
      ('finish_reason_content_filter', 200, 'content_filter'),
      ('provider_http_policy', 403, 'content_policy_violation'),
    ]) {
      final parsed = ResearchTraceError.fromJson(
        error(cause, http: http, provider: provider),
      );
      expect(parsed.refusalCause, cause);
      expect(parsed.httpStatus, http);
      expect(parsed.providerCode, provider);
    }
    for (final invalid in [
      error('PRIVATE_REFUSAL_TEXT'),
      error('message_refusal', http: 403),
      error('provider_http_policy', provider: 'permission_denied'),
      {...error('message_refusal'), 'provider_code': 'PRIVATE_PROVIDER_BODY'},
      {...error('message_refusal'), 'operation': 'PRIVATE_OPERATION'},
    ]) {
      expect(ResearchTraceError.fromJson(invalid).refusalCause, isNull);
    }
    final old = ResearchTraceError.fromJson({
      'stage': 'photos',
      'code': 'photo_lookup_failed',
    });
    expect(old.code, 'photo_lookup_failed');
    expect(old.refusalCause, isNull);
    final unknown = ResearchTraceError.fromJson({
      'stage': 'PRIVATE_STAGE',
      'code': 'PRIVATE_ERROR',
      'provider_code': 'PRIVATE_PROVIDER',
    });
    expect(unknown.code, 'other');
    expect(unknown.stage, isNull);
    expect(unknown.providerCode, isNull);
    final result = ResearchTraceRetrievalResult.fromJson({
      'url_redacted': true,
      'source_origin': 'https://example.org',
      'url': 'https://example.org/PRIVATE_LONG_PATH',
    });
    expect(result.url, isNull);
    expect(result.sourceOriginHost, 'example.org');
    for (final origin in [
      'https://example.org/path',
      'https://example.org?secret=abc',
      'https://a@example.org',
      'https://127.0.0.1',
      'http://example.org',
      'https://private.internal',
      'https://example.org/',
      'https://password.example.org',
      'https://example.org:443',
    ]) {
      expect(
        ResearchTraceRetrievalResult.fromJson({
          'url_redacted': true,
          'source_origin': origin,
        }).sourceOriginHost,
        isNull,
      );
    }
    expect(
      ResearchTraceRetrievalResult.fromJson({
        'source_origin': 'https://example.org',
      }).sourceOriginHost,
      isNull,
    );
    final refused = ResearchTraceRun.fromJson({
      ...trace(),
      'raw_ai_answer': 'PRIVATE_REFUSAL_TEXT',
      'errors': [error('message_refusal')],
    });
    expect(refused.rawAnswer, isNull);
    expect(refused.rawStatus, 'provider_refusal_hidden');
    expect(ResearchTraceRun.fromJson(trace()).rawAnswer, raw);
  });
  for (final (design, width) in [('glass', 320.0), ('classic', 390.0)]) {
    testWidgets(
      '$design owner trace shows safe refusal and non-clickable redacted host',
      (tester) async {
        SharedPreferences.setMockInitialValues(prefs('owner', design: design));
        final calls = <http.Request>[];
        final result = {
          ...trace(status: 'failed'),
          'raw_ai_answer': 'PRIVATE_REFUSAL_TEXT',
          'retrieval': [
            {
              'language': 'en',
              'query': 'Public temple',
              'status': 'completed',
              'results': [
                {
                  'url_redacted': true,
                  'source_origin': 'https://example.org',
                  'url': 'https://example.org/PRIVATE_LONG_PATH',
                  'decision': 'discovery_only',
                  'reason': 'source_not_approved',
                },
                {
                  'url_redacted': true,
                  'source_origin': 'https://example.org/PRIVATE_ORIGIN_PATH',
                  'decision': 'rejected',
                  'reason': 'invalid_source_url',
                },
              ],
            },
          ],
          'errors': [
            {
              'stage': 'extracting',
              'code': 'refused',
              'http_status': 200,
              'provider_code': 'content_filter',
              'operation': 'chat',
              'refusal_cause': 'message_refusal',
              'message': 'PRIVATE_PROVIDER_BODY',
            },
          ],
        };
        await http.runWithClient(
          () async {
            await openHouse(tester, width: width);
            await tester.ensureVisible(ownerButton);
            await tester.pumpAndSettle();
            await tester.tap(ownerButton);
            await tester.pumpAndSettle();
            final origin = find.text('Адрес скрыт; источник: example.org');
            await visible(tester, origin);
            expect(origin, findsOneWidget);
            expect(
              find.ancestor(of: origin, matching: find.byType(TextButton)),
              findsNothing,
            );
            expect(find.text('Адрес скрыт'), findsOneWidget);
            final refusal = find.text(
              'Причина отказа: Модель явно вернула отказ в ответе',
            );
            await visible(tester, refusal);
            expect(refusal, findsOneWidget);
            expect(find.text('HTTP: 200'), findsOneWidget);
            expect(find.text('Код сервиса: content_filter'), findsOneWidget);
            expect(find.textContaining('PRIVATE_'), findsNothing);
            expect(find.text('Показать исходный ответ'), findsNothing);
            expect(calls.where((r) => r.method != 'GET'), isEmpty);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            calls.add(r);
            if (r.url.path == listPath)
              return jsonResponse({
                'runs': [summary(status: 'failed')],
                'total': 1,
              });
            if (r.url.path == '$listPath/run-new') return jsonResponse(result);
            return common(r) ?? http.Response('', 404);
          }),
        );
      },
    );
  }
  for (final (cityId, design, width) in [
    ('msk', 'glass', 320.0),
    ('bangkok', 'classic', 390.0),
  ]) {
    testWidgets(
      '$cityId restored trace accessible with new research disabled, verified owner read only',
      (tester) async {
        final featureId = metro.id(cityId),
            houseData = metroPhoto.house(cityId);
        final list = '/v1/feature/$featureId/research/traces';
        SharedPreferences.setMockInitialValues({
          'location.cities': json.encode(metroPhoto.catalog()),
          'location.city': cityId,
          'appearance.design': design,
          'appearance.animations': false,
          'account.session': 'owner',
        });
        final calls = <http.Request>[];
        final run = {
          ...summary(status: 'failed'),
          'city': cityId,
          'feature_id': featureId,
        };
        await http.runWithClient(
          () async {
            await launch(tester, width: width, loadCities: true);
            await tester.tap(find.text('Parity $cityId').first);
            await tester.pumpAndSettle();
            if (ownerButton.evaluate().isEmpty)
              await tester.scrollUntilVisible(
                ownerButton,
                180,
                scrollable: find.byType(Scrollable).first,
              );
            await tester.ensureVisible(ownerButton);
            await tester.pumpAndSettle();
            await tester.tap(ownerButton);
            await tester.pumpAndSettle();
            expect(page, findsOneWidget);
            expect(
              find.byKey(const ValueKey('research-run-run-new')),
              findsOneWidget,
            );
            expect(calls.where((r) => r.method != 'GET'), isEmpty);
            expect(
              calls
                  .where((r) => r.url.path.startsWith(list))
                  .every((r) => r.headers['Authorization'] == 'Bearer owner'),
              isTrue,
            );
          },
          () => MockClient((r) async {
            calls.add(r);
            if (r.url.path == '/v1/cities')
              return jsonResponse(metroPhoto.catalog());
            if (r.url.path == '/v1/city/houses')
              return jsonResponse({
                'houses': [houseData],
                'total': 1,
              });
            if (r.url.path == '/v1/feature/$featureId')
              return jsonResponse({
                ...metro.detail(cityId),
                'house': houseData,
              });
            if (r.url.path == list)
              return jsonResponse({
                'runs': [run],
                'total': 1,
              });
            if (r.url.path == '$list/run-new')
              return jsonResponse({...trace(status: 'failed'), ...run});
            return http.Response('', 404);
          }),
        );
      },
    );
  }
  testWidgets(
    'Bangkok visitor cannot open owner trace even if the research route is disabled',
    (tester) async {
      const cityId = 'bangkok';
      final featureId = metro.id(cityId), houseData = metroPhoto.house(cityId);
      final list = '/v1/feature/$featureId/research/traces';
      SharedPreferences.setMockInitialValues({
        'location.cities': json.encode(metroPhoto.catalog()),
        'location.city': cityId,
        'appearance.design': 'classic',
        'appearance.animations': false,
        'account.session': 'visitor',
      });
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await launch(tester, width: 390, loadCities: true);
          await tester.tap(find.text('Parity bangkok').first);
          await tester.pumpAndSettle();
          final details = find.text('Об источниках и данных');
          if (details.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              details,
              180,
              scrollable: find.byType(Scrollable).first,
            );
          }
          await tester.ensureVisible(details);
          await tester.pumpAndSettle();
          expect(ownerButton, findsNothing);
          expect(calls.where((r) => r.url.path == list), hasLength(1));
          expect(calls.where((r) => r.method != 'GET'), isEmpty);
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == '/v1/cities')
            return jsonResponse(metroPhoto.catalog());
          if (r.url.path == '/v1/city/houses')
            return jsonResponse({
              'houses': [houseData],
              'total': 1,
            });
          if (r.url.path == '/v1/feature/$featureId')
            return jsonResponse({...metro.detail(cityId), 'house': houseData});
          if (r.url.path == list) return http.Response('', 403);
          return http.Response('', 404);
        }),
      );
    },
  );

  for (final (design, motion) in [('glass', true), ('classic', false)]) {
    testWidgets(
      '$design: a common search shows its steps, losses, quotes and cost',
      (tester) async {
        SharedPreferences.setMockInitialValues(
          prefs('owner', design: design, motion: motion),
        );
        final calls = <http.Request>[];
        final run = {
          ...summary(),
          'research_algorithm': 'unified',
          'unified_mode': 'auto',
          'target_address': 'Тверская улица, 10',
          'requested_fields': ['years', 'style'],
          'events': [
            {'stage': 'searching_web', 'status': 'started', 'elapsed_ms': 0},
            {
              'stage': 'reading_sources',
              'status': 'started',
              'elapsed_ms': 1000,
            },
            {'stage': 'done', 'status': 'completed', 'elapsed_ms': 4000},
          ],
          'retrieval': [
            {
              'language': 'ru',
              'query': 'Тверская 10 год постройки',
              'status': 'completed',
              'results': [
                {
                  'url': 'https://example.org/good',
                  'title': 'Дом на Тверской, 10',
                  'decision': 'selected',
                  'reason': 'source_evidence_selected',
                  'duration_ms': 300,
                  'fields': ['years'],
                },
                {
                  'url': 'https://example.com/closed',
                  'decision': 'rejected',
                  'reason': 'robots_disallow',
                  'duration_ms': 20,
                },
                {
                  'url': 'https://www.moscowmap.ru/streets/a/b.html',
                  'decision': 'rejected',
                  'reason': 'evidence_value_missing',
                  'searched': ['Описание: Тверская улица, дом 10: 5 этажей.'],
                },
              ],
            },
          ],
          'facts': [
            {
              'field': 'years',
              'value': '1911',
              'source_url': 'https://example.org/good',
              'decision': 'ai_found',
              'reason': 'accepted_ai_found',
              'precision': 'literal_public_page',
              'excerpt': 'Москва, Тверская улица, 10. Год постройки: 1911.',
            },
          ],
          'calls': [
            {
              'operation': 'direct_web',
              'outcome': 'observed',
              'http_status': 200,
              'estimated_milli_rub': 488,
            },
          ],
        };
        await http.runWithClient(
          () async {
            await openHouse(tester, width: 390);
            await tester.ensureVisible(ownerButton);
            await tester.pumpAndSettle();
            await tester.tap(ownerButton);
            await tester.pumpAndSettle();
            for (final text in [
              'Тверская улица, 10',
              'Открытые страницы',
              'example.org: год постройки',
              'example.com: сайт запретил автоматическое чтение',
              'Чего не хватало и что нашли',
              'Не найдено',
              'Дом на Тверской, 10',
              'Причина: В заголовке и описании нет года постройки',
              'Где искали год',
              'Описание: Тверская улица, дом 10: 5 этажей.',
              '«Москва, Тверская улица, 10. Год постройки: 1911.»',
              'Оценка по тарифу: 0,49 ₽',
            ]) {
              await visible(tester, find.text(text).first);
              expect(tester.takeException(), isNull, reason: text);
            }
            expect(calls.where((r) => r.method != 'GET'), isEmpty);
          },
          () => MockClient((r) async {
            calls.add(r);
            if (r.url.path == listPath)
              return jsonResponse({
                'runs': [summary()],
                'total': 1,
              });
            if (r.url.path == '$listPath/run-new') return jsonResponse(run);
            return common(r) ?? http.Response('', 404);
          }),
        );
      },
    );
  }
}
