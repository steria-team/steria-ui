import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'settings_navigation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/account/ai_expenses.dart';
import 'package:steriaf/bloc/account/msk_smart_experiment.dart';

import 'msk_photo_experiment_test.dart' as settings;
import 'owner_expense_settings_test.dart' as expenses;

const path = '/v1/admin/msk-smart-experiment';
final id = mskSmartTargets.keys.first;
final other = mskSmartTargets.keys.elementAt(1);
final panel = find.byKey(const PageStorageKey('owner-msk-smart-experiment'));
final refresh = find.byKey(const ValueKey('msk-smart-refresh'));
Finder start(String target) => find.byKey(ValueKey('msk-smart-start-$target'));
const diagnostics = {
  'returned_hits': 5, 'snippet_hits': 4, 'exact_address_clues': 2,
  'known_source_rank': 2, 'pdf_hits': 1, 'reviewed_route_hits': 2,
  'unreviewed_route_hits': 2, 'unsafe_hits': 1,
  'raw_snippet': 'do not render smart snippet', 'raw_url': 'https://private.example/path',
};
Map<String, dynamic> status({bool enabled = true, List<Map<String, dynamic>> attempts = const []}) => {
  'version': 1, 'enabled': enabled, 'allowed_ids': mskSmartTargets.keys.toList(),
  'reserved_milli_rub': attempts.length * 2000, 'max_milli_rub': 8000,
  'attempts': attempts,
};
Map<String, dynamic> attempt(String id, String state, {Object? counts = diagnostics}) => {
  'id': id, 'at': '2026-12-31T07:00:00Z', 'state': state,
  'experiment_id': mskSmartTargets.keys.toList().indexOf(id).toRadixString(16).padLeft(32, '0'),
  'diagnostics': ?counts,
};

void main() {
  test('exact four IDs, separate cap, immutable attempts and aggregate-only accounting', () {
    final fresh = MskSmartExperiment.parse(status());
    expect(fresh.canStart(id), isTrue);
    expect(fresh.canStart('msk-osm-way-31251336'), isFalse);
    expect(MskSmartExperiment.parse(status(enabled: false)).canStart(id), isFalse);
    expect(() => MskSmartExperiment.parse({...status(), 'max_milli_rub': 9000}), throwsFormatException);
    expect(() => MskSmartExperiment.parse({...status(), 'allowed_ids': [id]}), throwsFormatException);
    expect(() => MskSmartExperiment.parse({...status(), 'reserved_milli_rub': 2000}), throwsFormatException);
    expect(() => MskSmartExperiment.parse(status(attempts: [attempt(id, 'reserved'), attempt(id, 'unknown')])), throwsFormatException);
    expect(MskSmartExperiment.parse(status(attempts: [attempt(id, 'unknown')])).canStart(other), isFalse);
    expect(MskSmartExperiment.parse(status(attempts: [attempt(id, 'reserved')])).canStart(other), isFalse);
    final completed = MskSmartExperiment.parse(status(attempts: [attempt(id, 'complete_unverified')]));
    expect(completed.canStart(id), isFalse);
    expect(completed.canStart(other), isTrue);
    expect(completed.attempts[id]!.diagnostics!.knownRank, 2);
    expect(MskSmartExperiment.parse(status(attempts: [attempt(id, 'complete_unverified', counts: {...diagnostics, 'known_source_rank': 0})])).attempts[id]!.diagnostics!.knownRank, 0);
    for (final invalid in [
      {...diagnostics, 'exact_address_clues': 5}, {...diagnostics, 'known_source_rank': 6},
      {...diagnostics, 'unsafe_hits': 0}, {...diagnostics, 'returned_hits': -1},
    ]) {
      expect(MskSmartExperiment.parse(status(attempts: [attempt(id, 'complete_unverified', counts: invalid)])).attempts[id]!.diagnostics, isNull);
    }
    expect(MskSmartExperiment.parse(status(attempts: [for (final target in mskSmartTargets.keys) attempt(target, 'complete_unverified')])).canStart(other), isFalse);
    expect(expenseOperationLabel('smart_web_search'), 'SMART-поиск');
    expect(expenseWorkflowLabel('msk_smart_experiment'), 'SMART · эксперимент Москвы');
  });

  for (final design in ['glass', 'classic']) {
    testWidgets('$design 320: GET-only open, cancel then one exact confirmed SMART POST', (tester) async {
      final requests = <http.Request>[];
      final rows = <Map<String, dynamic>>[];
      await http.runWithClient(() async {
        await settings.open(tester, design, 'owner');
        await settings.tapVisible(tester, panel);
        expect(find.textContaining('0 ₽ из 8 ₽'), findsOneWidget);
        expect(find.text('1-й Новокузнецкий переулок, 1'), findsOneWidget);
        expect(find.text(id), findsOneWidget);
        expect(start('msk-osm-way-31251336'), findsNothing);
        expect(requests.where((r) => r.method == 'POST'), isEmpty);
        await settings.tapVisible(tester, start(id));
        expect(find.text('Запустить платный SMART-поиск?'), findsOneWidget);
        expect(find.textContaining('резерв 2 ₽'), findsWidgets);
        await tester.tap(find.text('Отмена'));
        await tester.pumpAndSettle();
        expect(requests.where((r) => r.method == 'POST'), isEmpty);
        await settings.tapVisible(tester, start(id));
        await tester.tap(find.text('Подтвердить · 2 ₽'));
        await tester.pumpAndSettle();
        final posts = requests.where((r) => r.method == 'POST').toList();
        expect(posts, hasLength(1));
        expect(posts.single.url.path, '$path/start');
        expect(posts.single.url.hasQuery, isFalse);
        expect(json.decode(posts.single.body), {'building_id': id, 'confirm': true});
        expect(posts.single.headers['Authorization'] ?? posts.single.headers['authorization'], 'Bearer owner');
        expect(posts.single.headers['X-Steria-Intent'] ?? posts.single.headers['x-steria-intent'], 'explicit-search');
        expect(find.text('Известный источник на позиции 2'), findsOneWidget);
        expect(find.textContaining('подсказок точного адреса: 2'), findsOneWidget);
        expect(find.textContaining('маршрутов с проверенными правилами: 2'), findsOneWidget);
        expect(find.textContaining('do not render smart snippet'), findsNothing);
        expect(find.textContaining('private.example/path'), findsNothing);
        expect(tester.widget<OutlinedButton>(start(id)).onPressed, isNull);
        expect(tester.widget<OutlinedButton>(start(other)).onPressed, isNotNull);
        await settings.tapVisible(tester, refresh);
        expect(requests.where((r) => r.method == 'POST'), hasLength(1));
        final account = tester.element(panel).read<AccountCubit>();
        await account.signOut();
        await tester.pumpAndSettle();
        expect(panel, findsNothing);
        expect(find.text(id), findsNothing);
        expect(tester.takeException(), isNull);
      }, () => MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/v1/admin/ai-expenses') return settings.expenseResponse(request);
        if (request.url.path == path && request.method == 'GET') return expenses.jsonResponse(status(attempts: rows));
        if (request.url.path == '$path/start' && request.method == 'POST') {
          rows.add(attempt(id, 'complete_unverified'));
          return expenses.jsonResponse({'attempts': rows});
        }
        return http.Response('', 404);
      }));
    });
    testWidgets('$design: guest and visitor cannot read or dispatch SMART', (tester) async {
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        await settings.open(tester, design, null);
        expect(panel, findsNothing);
        await settings.open(tester, design, 'visitor');
        expect(panel, findsNothing);
        expect(requests.where((r) => r.url.path.startsWith(path)), isEmpty);
        expect(requests.where((r) => r.method == 'POST'), isEmpty);
      }, () => MockClient((request) async {
        requests.add(request);
        return http.Response('', request.url.path == '/v1/admin/ai-expenses' ? 403 : 404);
      }));
    });
  }

  testWidgets('expense owner still needs separate SMART owner GET permission', (tester) async {
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      await settings.open(tester, 'glass', 'owner');
      expect(panel, findsNothing);
      expect(requests.where((r) => r.url.path == path && r.method == 'GET'), isNotEmpty);
      expect(requests.where((r) => r.method == 'POST'), isEmpty);
    }, () => MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v1/admin/ai-expenses') return settings.expenseResponse(request);
      return http.Response('', request.url.path == path ? 403 : 404);
    }));
  });

  for (final outcome in ['409', 'network']) {
    testWidgets('SMART $outcome unknown locks all, refresh/reopen GET only', (tester) async {
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        await settings.open(tester, 'glass', 'owner');
        await settings.tapVisible(tester, panel);
        await settings.tapVisible(tester, start(id));
        await tester.tap(find.text('Подтвердить · 2 ₽'));
        await tester.pumpAndSettle();
        expect(requests.where((r) => r.method == 'POST'), hasLength(1));
        expect(tester.widget<OutlinedButton>(start(id)).onPressed, isNull);
        expect(tester.widget<OutlinedButton>(start(other)).onPressed, isNull);
        expect(find.text('Исход неизвестен · повтор запрещён'), findsOneWidget);
        expect((await SharedPreferences.getInstance()).getString(mskSmartPendingKey), id);
        await settings.tapVisible(tester, refresh);
        await returnToSettingsRoot(tester);
        await tester.tap(find.text('Поиск').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Настройки').last);
        await tester.pumpAndSettle();
        await openCompactSettingsSection(tester, 'experiments');
        if (start(id).evaluate().isEmpty) await settings.tapVisible(tester, panel);
        expect(tester.widget<OutlinedButton>(start(other)).onPressed, isNull);
        expect(requests.where((r) => r.method == 'POST'), hasLength(1));
        expect(tester.takeException(), isNull);
      }, () => MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/v1/admin/ai-expenses') return settings.expenseResponse(request);
        if (request.url.path == path && request.method == 'GET') return expenses.jsonResponse(status());
        if (request.url.path == '$path/start' && request.method == 'POST') {
          if (outcome == 'network') throw http.ClientException('unknown');
          return http.Response('', 409);
        }
        return http.Response('', 404);
      }));
    });
  }

  testWidgets('stale SMART permission revoked at confirm preflight: no POST', (tester) async {
    bool enabled = true;
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      await settings.open(tester, 'classic', 'owner');
      await settings.tapVisible(tester, panel);
      await settings.tapVisible(tester, start(id));
      enabled = false;
      await tester.tap(find.text('Подтвердить · 2 ₽'));
      await tester.pumpAndSettle();
      expect(tester.widget<OutlinedButton>(start(id)).onPressed, isNull);
      expect(requests.where((r) => r.method == 'POST'), isEmpty);
      expect(find.textContaining('Недоступен · 0 ₽ из 8 ₽'), findsOneWidget);
    }, () => MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v1/admin/ai-expenses') return settings.expenseResponse(request);
      if (request.url.path == path && request.method == 'GET') return expenses.jsonResponse(status(enabled: enabled));
      return http.Response('', 404);
    }));
  });
}
