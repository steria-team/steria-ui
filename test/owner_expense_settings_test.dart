import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/ai_expenses.dart';
import 'research_job_diagnostics_test.dart' as diagnostics;
import 'package:steriaf/bloc/account/account.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'launch.dart';
import 'settings_navigation.dart';

Map<String, dynamic> ledger(String day, {int offset = 0}) => {
  'day': day,
  'currency': 'RUB',
  'coverage_started_at': '2026-12-31T00:00:00Z',
  'historical_complete': false,
  'call_count': 2,
  'reserved_milli_rub': 30000,
  'estimated_milli_rub': 14280,
  'actual_milli_rub': null,
  'unknown_exposure_milli_rub': 4000,
  'unpriced_call_count': 1,
  'by_operation': [
    {
      'operation': 'drawing_image',
      'call_count': 2,
      'reserved_milli_rub': 30000,
      'estimated_milli_rub': 14280,
      'unknown_exposure_milli_rub': 4000,
      'unpriced_call_count': 1,
    },
  ],
  'calls': [
    {
      'id': 'fixture-$offset',
      'operation': 'drawing_image',
      'workflow': 'drawing_beta',
      'price_status': offset == 0 ? 'unknown' : 'partial',
      'result': offset == 0 ? 'network_unknown' : 'provider_incomplete',
      'started_at': '2026-12-31T00:10:00Z',
      'outcome': offset == 0 ? 'unknown' : 'observed',
      'reserved_milli_rub': 3000,
      'estimated_milli_rub': offset == 0 ? null : 14280,
      'actual_milli_rub': null,
    },
  ],
  'next_offset': offset == 0 ? 1 : null,
};

http.Response jsonResponse(Object value, [int status = 200]) => http.Response.bytes(
  utf8.encode(json.encode(value)), status,
  headers: {'content-type': 'application/json'},
);

void main() {
  test('money is integer thousandths, unknown invoices stay null, exact period', () {
    expect(formatExpenseRub(14280), '14,28 ₽');
    expect(formatExpenseRub(3), '0,003 ₽');
    expect(formatExpenseRub(0), '0 ₽');
    final input = ledger('2026-12-31');
    final data = AiExpenses.parse(input, requestedDay: '2026-12-31', offset: 0, limit: 25);
    expect(data.actual, isNull);
    expect(data.estimated, 14280);
    expect(data.unknownExposure, 4000);
    expect(data.calls.single.estimated, isNull);
    expect(expenseWorkflowLabel(data.calls.single.workflow), 'ИИ Бета');
    expect(expensePriceLabel(data.calls.single.priceStatus), 'Цена неизвестна.');
    expect(expensePriceLabel('partial'), 'Учтена только известная часть цены.');
    expect(expenseWorkflowLabel('unified_research'), 'Единый поиск');
    expect(data.nextOffset, 1);
    expect(() => AiExpenses.parse(input, requestedDay: 'all', offset: 0, limit: 25), throwsFormatException);
    expect(() => AiExpenses.parse({...input, 'estimated_milli_rub': -1}, requestedDay: '2026-12-31', offset: 0, limit: 25), throwsFormatException);
  });

  Future<void> open(WidgetTester tester, String design, String? session) async {
    SharedPreferences.setMockInitialValues({
      'appearance.design': design,
      'appearance.animations': false,
      'appearance.themeMode': design == 'glass' ? 'dark' : 'light',
      'account.session': ?session,
    });
    await launch(tester, width: 320);
    await tester.tap(find.text('Настройки').last);
    await tester.pumpAndSettle();
    if (session != null) await openCompactSettingsSection(tester, 'expenses');
  }

  Future<void> tapVisible(WidgetTester tester, Finder target) async {
    await Scrollable.ensureVisible(tester.element(target), alignment: .5);
    await tester.pumpAndSettle();
    if (target.hitTestable().evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        target.hitTestable(),
        100,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.pumpAndSettle();
    }
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target.hitTestable());
    await tester.pumpAndSettle();
  }

  final panel = find.byKey(const ValueKey('owner-expense-summary'));
  for (final design in ['glass', 'classic']) {
    testWidgets('$design: owner sees estimates separately and only GET requests', (tester) async {
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await open(tester, design, 'owner');
          if (panel.evaluate().isEmpty) {
            await tester.scrollUntilVisible(panel, 100,
                scrollable: find.byType(Scrollable).hitTestable().first);
          }
          expect(find.text('Расходы ИИ'), findsOneWidget);
          expect(find.text('≈ 14,28 ₽'), findsOneWidget);
          expect(find.text('30 ₽'), findsOneWidget);
          expect(find.text('4 ₽'), findsOneWidget);
          expect(find.text('Не получен'), findsOneWidget);
          expect(find.textContaining('Более ранние расходы не восстановлены'), findsOneWidget);
          final all = find.text('Всё учтённое');
          await tapVisible(tester, all);
          expect(find.text('Весь журнал'), findsOneWidget);
          final history = find.text('История обращений');
          await tapVisible(tester, history);
          expect(find.textContaining('Итог неизвестен'), findsWidgets);
          expect(find.text('ИИ Бета'), findsWidgets);
          expect(find.text('Цена неизвестна.'), findsOneWidget);
          final next = find.text('Дальше');
          await tapVisible(tester, next);
          final requests = calls.where((r) => r.url.path == '/v1/admin/ai-expenses');
          expect(requests.any((r) => r.url.queryParameters['day'] == 'all'), isTrue);
          expect(requests.any((r) => r.url.queryParameters['offset'] == '1'), isTrue);
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
          final account = tester.element(panel).read<AccountCubit>();
          await account.signOut();
          await tester.pumpAndSettle();
          expect(panel, findsNothing);
          expect(find.text('≈ 14,28 ₽'), findsNothing);
          expect(tester.takeException(), isNull);
        },
        () => MockClient((request) async {
          calls.add(request);
          if (request.url.path == '/v1/admin/ai-expenses') {
            expect(request.method, 'GET');
            expect(request.headers['Authorization'] ?? request.headers['authorization'], 'Bearer owner');
            final query = request.url.queryParameters;
            return jsonResponse(ledger(query['day']!, offset: int.parse(query['offset']!)));
          }
          return http.Response('', 404);
        }),
      );
    });

    testWidgets('$design: owner opens exact job trace only on explicit tap', (tester) async {
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        await open(tester, design, 'owner');
        if (panel.evaluate().isEmpty) {
          await tester.scrollUntilVisible(panel, 100,
              scrollable: find.byType(Scrollable).hitTestable().first);
        }
        expect(requests.where((r) => r.url.path.contains('/building-research/jobs/')), isEmpty);
        await tapVisible(tester, find.text('История обращений'));
        final button = find.byKey(const ValueKey('owner-research-diagnostics-${diagnostics.job}'));
        expect(button, findsOneWidget);
        await tapVisible(tester, button);
        expect(find.text('Диагностика поиска'), findsWidgets);
        expect(find.text('Кандидатов из поиска'), findsOneWidget);
        expect(find.text('Содержимое страницы не прошло проверку'), findsOneWidget);
        expect(find.textContaining('private.example/path'), findsNothing);
        expect(find.text('do not render private query'), findsNothing);
        expect(requests.where((r) => r.url.path.contains('/building-research/jobs/')).length, 1);
        expect(requests.where((r) => r.method == 'POST'), isEmpty);
        final account = tester.element(find.text('Кандидатов из поиска')).read<AccountCubit>();
        await account.signOut();
        await tester.pumpAndSettle();
        expect(find.text('Кандидатов из поиска'), findsNothing);
        expect(find.text('Содержимое страницы не прошло проверку'), findsNothing);
        expect(find.text('Доступ закрыт.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, () => MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/v1/admin/ai-expenses') {
          final result = ledger(request.url.queryParameters['day']!);
          (result['calls'] as List).first['unified_job_id'] = diagnostics.job;
          return jsonResponse(result);
        }
        if (request.url.path.endsWith('/jobs/${diagnostics.job}')) {
          expect(request.method, 'GET');
          return jsonResponse(diagnostics.trace());
        }
        return http.Response('', 404);
      }));
    });

    testWidgets('$design: guest and non-owner cannot see ledger', (tester) async {
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await open(tester, design, null);
          expect(panel, findsNothing);
          expect(calls.where((r) => r.url.path == '/v1/admin/ai-expenses'), isEmpty);
          await open(tester, design, 'visitor');
          expect(panel, findsNothing);
          expect(calls.where((r) => r.url.path == '/v1/admin/ai-expenses'), isNotEmpty);
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
        },
        () => MockClient((request) async {
          calls.add(request);
          return http.Response('', request.url.path == '/v1/admin/ai-expenses' ? 403 : 404);
        }),
      );
    });
  }

  testWidgets('owner read outage does not invent zero amounts', (tester) async {
    await http.runWithClient(
      () async {
        await open(tester, 'glass', 'owner');
        expect(panel, findsOneWidget);
        expect(find.textContaining('Журнал расходов временно недоступен'), findsOneWidget);
        expect(find.text('≈ 0 ₽'), findsNothing);
        expect(find.text('Не получен'), findsNothing);
      },
      () => MockClient((request) async {
        if (request.url.path == '/v1/admin/ai-expenses') return http.Response('', 503);
        if (request.url.path == '/v1/illustrations/stats') {
          return jsonResponse({
            'drawn': 1, 'failed': 0, 'drawn_today': 1, 'left_today': 5, 'per_day': 6,
            'owner': {'spent_usd': 1.0, 'since': '2026-12-30', 'notes': []},
          });
        }
        return http.Response('', 404);
      }),
    );
  });
}
