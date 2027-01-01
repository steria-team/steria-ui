import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'settings_navigation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/account/ai_expenses.dart';
import 'package:steriaf/bloc/account/msk_photo_experiment.dart';

import 'msk_photo_experiment_test.dart' as v1;
import 'owner_expense_settings_test.dart' as expenses;

const path = '/v1/admin/msk-photo-experiment-v2';
final id = mskPhotoV2Targets.keys.first;
final other = mskPhotoV2Targets.keys.elementAt(1);
final rank2 = mskPhotoTargets.keys.first;
final panel = find.byKey(const PageStorageKey('owner-msk-photo-experiment-v2'));
Finder start(String id) => find.byKey(ValueKey('msk-photo-v2-start-$id'));
final refresh = find.byKey(const ValueKey('msk-photo-v2-refresh'));

const diagnostics = {
  'returned_hits': 8, 'inspected_hits': 7, 'retained_candidates': 2,
  'duplicate_candidates': 1, 'filtered_unsafe': 1, 'filtered_host': 1,
  'filtered_identity_hint': 2, 'truncated_hits': 1,
};
Map<String, dynamic> status({bool enabled = true, List<Map<String, dynamic>> attempts = const []}) => {
  'version': 2,
  'enabled': enabled,
  if (enabled) 'allowed_ids': mskPhotoV2Targets.keys.toList(),
  if (enabled) 'max_variant': 2,
  'reserved_milli_rub': attempts.length * 1000,
  'max_milli_rub': 4000,
  'attempts': attempts,
};
Map<String, dynamic> attempt(String id, String state, {Object? counts = diagnostics}) => {
  'id': id, 'variant': 2, 'state': state, 'at': '2026-12-31T06:10:00Z',
  'diagnostics': ?counts,
  'unverified_candidates': [
    {'commons_title': 'File:Second candidate.jpg', 'source_page': 'https://pastvu.com/p/42'},
    {'source_page': 'https://pastvu.com/p/42?token=secret'},
  ],
};
final firstStage = v1.status(attempts: [
  for (final target in mskPhotoTargets.keys)
    v1.attempt(target, 'complete_unverified', candidates: [
      if (target == rank2) {'commons_title': 'File:First candidate.jpg'},
    ]),
]);

void main() {
  test('stage 2 is exact four failures, distinct cap, variant, status and bounded diagnostics', () {
    MskPhotoExperiment parse(Object? raw) => MskPhotoExperiment.parse(raw, stage: MskPhotoStage.second);
    final fresh = parse(status());
    expect(fresh.allowed, mskPhotoV2Targets.keys.toSet());
    expect(fresh.canStart(rank2), isFalse);
    expect(fresh.canStart(id), isTrue);
    expect(fresh.stage.cap, 4000);
    expect(parse(status(enabled: false)).canStart(id), isFalse);
    expect(() => parse({...status(), 'allowed_ids': [rank2, ...mskPhotoV2Targets.keys]}), throwsFormatException);
    expect(() => parse({...status(), 'max_milli_rub': 5000}), throwsFormatException);
    expect(() => parse({...status(), 'max_variant': 1}), throwsFormatException);
    expect(() => parse(v1.status()), throwsFormatException);
    expect(() => parse(status(attempts: [attempt(rank2, 'complete_unverified')])), throwsFormatException);
    final done = parse(status(attempts: [attempt(id, 'complete_unverified')]));
    expect(done.canStart(id), isFalse);
    expect(done.canStart(other), isTrue);
    expect(done.attempts[id]!.diagnostics!.identityHint, 2);
    expect(done.attempts[id]!.sources.map((s) => s.host), ['commons.wikimedia.org', 'pastvu.com']);
    expect(parse(status(attempts: [attempt(id, 'complete_unverified', counts: {...diagnostics, 'returned_hits': 9})])).attempts[id]!.diagnostics, isNull);
    expect(parse(status(attempts: [attempt(id, 'complete_unverified', counts: null)])).attempts[id]!.diagnostics, isNull);
    expect(parse(status(attempts: [attempt(id, 'unknown')])).canStart(other), isFalse);
    expect(parse(status(attempts: [attempt(id, 'reserved')])).attempts[id]!.diagnostics, isNull);
    expect(parse(status(attempts: [for (final target in mskPhotoV2Targets.keys) attempt(target, 'complete_unverified')])).canStart(other), isFalse);
    expect(expenseWorkflowLabel('msk_photo_experiment'), 'Фото Москвы · эксперимент 1');
    expect(expenseWorkflowLabel('msk_photo_experiment_v2'), 'Фото Москвы · эксперимент 2');
  });

  for (final design in ['glass', 'classic']) {
    testWidgets('$design 320: v1 immutable, second stage GET only until explicit confirmation, one exact POST', (tester) async {
      final requests = <http.Request>[];
      final rows = <Map<String,dynamic>>[];
      await http.runWithClient(() async {
        await v1.open(tester, design, 'owner');
        await v1.tapVisible(tester, v1.panel);
        expect(find.textContaining('5 ₽ из 5 ₽'), findsOneWidget);
        expect(find.text('File:First candidate.jpg'), findsOneWidget);
        expect(tester.widget<OutlinedButton>(v1.start(rank2)).onPressed, isNull);
        await v1.tapVisible(tester, find.text('Москва · эксперимент поиска фото')); // collapse first history, preserved
        await v1.tapVisible(tester, panel);
        expect(find.textContaining('0 ₽ из 4 ₽'), findsOneWidget);
        expect(find.textContaining('общий резерв двух этапов не более 9 ₽'), findsOneWidget);
        expect(start(rank2), findsNothing);
        expect(find.text(id), findsOneWidget);
        expect(requests.where((r) => r.method == 'POST'), isEmpty);
        await v1.tapVisible(tester, start(id));
        expect(find.textContaining('Вариант 2 · резерв 1 ₽'), findsOneWidget);
        await tester.tap(find.text('Отмена'));
        await tester.pumpAndSettle();
        expect(requests.where((r) => r.method == 'POST'), isEmpty);
        await v1.tapVisible(tester, start(id));
        await tester.tap(find.text('Подтвердить · 1 ₽'));
        await tester.pumpAndSettle();
        final posts = requests.where((r) => r.method == 'POST').toList();
        expect(posts, hasLength(1));
        expect(posts.single.url.path, '$path/$id/2');
        expect(posts.single.url.hasQuery, isFalse);
        expect(posts.single.body, isEmpty);
        expect(posts.single.headers['X-Steria-Intent'] ?? posts.single.headers['x-steria-intent'], 'explicit-search');
        expect(posts.single.headers['Authorization'] ?? posts.single.headers['authorization'], 'Bearer owner');
        expect(find.text('File:Second candidate.jpg'), findsOneWidget);
        expect(find.text('https://pastvu.com/p/42'), findsOneWidget);
        expect(find.textContaining('token=secret'), findsNothing);
        expect(find.text('Получено: 8 · просмотрено: 7 · оставлено кандидатов: 2'), findsOneWidget);
        expect(find.textContaining('конфликт номера или корпуса: 2'), findsOneWidget);
        expect(tester.widget<OutlinedButton>(start(id)).onPressed, isNull);
        expect(tester.widget<OutlinedButton>(start(other)).onPressed, isNotNull);
        await v1.tapVisible(tester, refresh);
        expect(requests.where((r) => r.method == 'POST'), hasLength(1));
        expect(requests.where((r) => r.url.host == 'commons.wikimedia.org' || r.url.host == 'pastvu.com'), isEmpty);
        await v1.tapVisible(tester, find.text('Москва · эксперимент поиска фото · этап 2')); // v2 closed
        await v1.tapVisible(tester, v1.panel);
        expect(find.text('File:First candidate.jpg'), findsOneWidget);
        expect(find.textContaining('5 ₽ из 5 ₽'), findsOneWidget);
        expect(tester.widget<OutlinedButton>(v1.start(rank2)).onPressed, isNull);
        final account = tester.element(v1.panel).read<AccountCubit>();
        await account.signOut();
        await tester.pumpAndSettle();
        expect(panel, findsNothing);
        expect(v1.panel, findsNothing);
        expect(tester.takeException(), isNull);
      }, () => MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/v1/admin/ai-expenses') return v1.expenseResponse(request);
        if (request.url.path == v1.path && request.method == 'GET') return expenses.jsonResponse(firstStage);
        if (request.url.path == path && request.method == 'GET') return expenses.jsonResponse(status(attempts: rows));
        if (request.url.path == '$path/$id/2' && request.method == 'POST') {
          rows.add(attempt(id, 'complete_unverified'));
          return expenses.jsonResponse({'attempts': rows});
        }
        return http.Response('', 404);
      }));
    });
    testWidgets('$design: guest or non-owner never sees stage 2', (tester) async {
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        await v1.open(tester, design, null);
        expect(panel, findsNothing);
        await v1.open(tester, design, 'visitor');
        expect(panel, findsNothing);
        expect(requests.where((r) => r.url.path.startsWith(path)), isEmpty);
        expect(requests.where((r) => r.method == 'POST'), isEmpty);
      }, () => MockClient((request) async {
        requests.add(request);
        return http.Response('', request.url.path == '/v1/admin/ai-expenses' ? 403 : 404);
      }));
    });
  }

  for (final response in ['409', 'network']) {
    testWidgets('stage 2 $response uncertain locks four, GET only refresh and reopen, separate local key', (tester) async {
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        await v1.open(tester, 'glass', 'owner');
        await v1.tapVisible(tester, panel);
        await v1.tapVisible(tester, start(id));
        await tester.tap(find.text('Подтвердить · 1 ₽'));
        await tester.pumpAndSettle();
        expect(requests.where((r) => r.method == 'POST'), hasLength(1));
        expect(tester.widget<OutlinedButton>(start(id)).onPressed, isNull);
        expect(tester.widget<OutlinedButton>(start(other)).onPressed, isNull);
        expect(find.text('Исход неизвестен · повтор запрещён'), findsOneWidget);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(mskPhotoV2PendingKey), id);
        expect(prefs.getString(mskPhotoPendingKey), isNull);
        await v1.tapVisible(tester, refresh);
        await returnToSettingsRoot(tester);
        await tester.tap(find.text('Поиск').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Настройки').last);
        await tester.pumpAndSettle();
        await openCompactSettingsSection(tester, 'experiments');
        if (start(id).evaluate().isEmpty) await v1.tapVisible(tester, panel);
        expect(tester.widget<OutlinedButton>(start(other)).onPressed, isNull);
        expect(requests.where((r) => r.method == 'POST'), hasLength(1));
        expect(tester.takeException(), isNull);
      }, () => MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/v1/admin/ai-expenses') return v1.expenseResponse(request);
        if (request.url.path == v1.path) return expenses.jsonResponse(firstStage);
        if (request.url.path == path && request.method == 'GET') return expenses.jsonResponse(status());
        if (request.url.path == '$path/$id/2' && request.method == 'POST') {
          if (response == 'network') throw http.ClientException('unknown');
          return http.Response('', 409);
        }
        return http.Response('', 404);
      }));
    });
  }

  testWidgets('stage 2 confirm revalidates exact availability; disabled preflight never posts', (tester) async {
    bool enabled = true;
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      await v1.open(tester, 'classic', 'owner');
      await v1.tapVisible(tester, panel);
      await v1.tapVisible(tester, start(id));
      enabled = false;
      await tester.tap(find.text('Подтвердить · 1 ₽'));
      await tester.pumpAndSettle();
      expect(tester.widget<OutlinedButton>(start(id)).onPressed, isNull);
      expect(requests.where((r) => r.method == 'POST'), isEmpty);
      expect(find.textContaining('Выключен · 0 ₽ из 4 ₽'), findsOneWidget);
    }, () => MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v1/admin/ai-expenses') return v1.expenseResponse(request);
      if (request.url.path == v1.path) return expenses.jsonResponse(firstStage);
      if (request.url.path == path && request.method == 'GET') return expenses.jsonResponse(status(enabled: enabled));
      return http.Response('', 404);
    }));
  });
}
