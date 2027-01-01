import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/account/msk_photo_experiment.dart';

import 'launch.dart';
import 'settings_navigation.dart';
import 'owner_expense_settings_test.dart' as expenses;

const path = '/v1/admin/msk-photo-experiment';
final id = mskPhotoTargets.keys.first;
final other = mskPhotoTargets.keys.elementAt(1);

Map<String, dynamic> status({bool enabled = true, List<Map<String, dynamic>> attempts = const []}) => {
  'version': 1,
  'enabled': enabled,
  if (enabled) 'allowed_ids': mskPhotoTargets.keys.toList(),
  if (enabled) 'max_variant': 1,
  'reserved_milli_rub': attempts.length * 1000,
  'max_milli_rub': 5000,
  'attempts': attempts,
};
Map<String, dynamic> attempt(String id, String state, {List<Object> candidates = const []}) => {
  'id': id,
  'variant': 1,
  'at': '2026-12-31T06:00:00Z',
  'state': state,
  'unverified_candidates': candidates,
};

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
  if (session != null) await openCompactSettingsSection(tester, 'experiments');
}

Future<void> tapVisible(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 120, scrollable: find.byType(Scrollable).hitTestable().first);
  }
  await Scrollable.ensureVisible(tester.element(target), alignment: .5);
  await tester.pumpAndSettle();
  if (target.hitTestable().evaluate().isEmpty) {
    await tester.scrollUntilVisible(target.hitTestable(), 120, scrollable: find.byType(Scrollable).hitTestable().first);
    await tester.pumpAndSettle();
  }
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
}

Finder start(String target) => find.byKey(ValueKey('msk-photo-start-$target'));
final panel = find.byKey(const PageStorageKey('owner-msk-photo-experiment'));
http.Response expenseResponse(http.Request request) => expenses.jsonResponse(
  expenses.ledger(request.url.queryParameters['day']!, offset: int.parse(request.url.queryParameters['offset']!)),
);

void main() {
  test('strict v1 allowlist, cap, no repeats and unverified source links only', () {
    final data = MskPhotoExperiment.parse(status());
    expect(data.canStart(id), isTrue);
    expect(data.canStart('msk-osm-way-999'), isFalse);
    expect(MskPhotoExperiment.parse(status(enabled: false)).canStart(id), isFalse);
    final done = MskPhotoExperiment.parse(status(attempts: [attempt(id, 'complete_unverified', candidates: [
      {'commons_title': 'File:Example.jpg', 'source_page': 'https://pastvu.com/p/42'},
      {'commons_title': 'File:Bad.svg', 'source_page': 'https://attacker.example/image.jpg'},
      {'source_page': 'https://pastvu.com/p/42?token=secret'},
    ])]));
    expect(done.canStart(id), isFalse);
    expect(done.canStart(other), isTrue);
    expect(done.attempts[id]!.sources.map((e) => e.host), ['commons.wikimedia.org', 'pastvu.com']);
    expect(MskPhotoExperiment.parse(status(attempts: [attempt(id, 'unknown')])).canStart(other), isFalse);
    expect(MskPhotoExperiment.parse(status(attempts: [attempt(id, 'reserved')])).canStart(other), isFalse);
    expect(() => MskPhotoExperiment.parse({...status(), 'allowed_ids': [id]}), throwsFormatException);
    expect(() => MskPhotoExperiment.parse({...status(), 'max_milli_rub': 6000}), throwsFormatException);
    expect(() => MskPhotoExperiment.parse({...status(), 'reserved_milli_rub': 1000}), throwsFormatException);
    expect(() => MskPhotoExperiment.parse(status(attempts: [attempt(id, 'reserved'), attempt(id, 'unknown')])), throwsFormatException);
  });

  for (final design in ['glass', 'classic']) {
    testWidgets('$design: owner opens and refreshes with GET only; a confirmed exact POST once', (tester) async {
      final requests = <http.Request>[];
      final rows = <Map<String, dynamic>>[];
      await http.runWithClient(() async {
        await open(tester, design, 'owner');
        await tapVisible(tester, panel);
        expect(find.text('Дегтярный пер., 6 с1'), findsOneWidget);
        expect(find.text(id), findsOneWidget);
        expect(find.textContaining('общий лимит 5 ₽'), findsOneWidget);
        expect(requests.where((r) => r.method == 'POST'), isEmpty);
        await tapVisible(tester, start(id));
        expect(find.text('Запустить платный поиск?'), findsOneWidget);
        await tester.tap(find.text('Отмена'));
        await tester.pumpAndSettle();
        expect(requests.where((r) => r.method == 'POST'), isEmpty);
        await tapVisible(tester, start(id));
        await tester.tap(find.text('Подтвердить · 1 ₽'));
        await tester.pumpAndSettle();
        final posts = requests.where((r) => r.method == 'POST').toList();
        expect(posts, hasLength(1));
        expect(posts.single.url.path, '$path/$id/1');
        expect(posts.single.url.hasQuery, isFalse);
        expect(posts.single.body, isEmpty);
        expect(posts.single.headers['X-Steria-Intent'] ?? posts.single.headers['x-steria-intent'], 'explicit-search');
        expect(posts.single.headers['Authorization'] ?? posts.single.headers['authorization'], 'Bearer owner');
        expect(find.text('Ответ получен · источники не проверены'), findsOneWidget);
        expect(find.text('Непроверенный источник: pastvu.com'), findsOneWidget);
        expect(find.text('File:Example photo.jpg'), findsOneWidget);
        expect(find.text('https://pastvu.com/p/42'), findsOneWidget);
        expect(find.textContaining('token=secret'), findsNothing);
        String? copied;
        final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
        final commons = Uri(scheme: 'https', host: 'commons.wikimedia.org', pathSegments: ['wiki', 'File:Example_photo.jpg']);
        final copy = find.byKey(ValueKey('msk-photo-copy-$id-$commons'));
        // Position the lazy settings row first. Its ordinary GETs must not
        // be attributed to the subsequent clipboard-only action.
        await tester.ensureVisible(copy);
        await tester.pumpAndSettle();
        if (copy.hitTestable().evaluate().isEmpty) {
          await tester.scrollUntilVisible(copy.hitTestable(), 120,
              scrollable: find.byType(Scrollable).hitTestable().first);
          await tester.pumpAndSettle();
        }
        expect(copy.hitTestable(), findsOneWidget);
        final beforeCopy = requests.length;
        await tester.tap(copy.hitTestable());
        await tester.pumpAndSettle();
        expect(copied, commons.toString());
        expect(requests.skip(beforeCopy).where((r) => r.method != 'GET' ||
            r.url.path.startsWith(path) || r.url.host == 'commons.wikimedia.org' ||
            r.url.host == 'pastvu.com'), isEmpty);
        expect(requests.where((r) => r.method == 'POST'), hasLength(1));
        expect(tester.widget<OutlinedButton>(start(id)).onPressed, isNull);
        expect(tester.widget<OutlinedButton>(start(other)).onPressed, isNotNull);
        await tapVisible(tester, find.byKey(const ValueKey('msk-photo-refresh')));
        expect(requests.where((r) => r.method == 'POST'), hasLength(1));
        final account = tester.element(panel).read<AccountCubit>();
        await account.signOut();
        await tester.pumpAndSettle();
        expect(panel, findsNothing);
        expect(find.text(id), findsNothing);
        expect(tester.takeException(), isNull);
      }, () => MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/v1/admin/ai-expenses') return expenseResponse(request);
        if (request.url.path == path && request.method == 'GET') return expenses.jsonResponse(status(attempts: rows));
        if (request.url.path == '$path/$id/1' && request.method == 'POST') {
          rows.add(attempt(id, 'complete_unverified', candidates: [
            {'source_page': 'https://pastvu.com/p/42', 'commons_title': 'File:Example photo.jpg'},
            {'source_page': 'https://pastvu.com/p/42?token=secret'},
          ]));
          return expenses.jsonResponse({'attempts': rows});
        }
        return http.Response('', 404);
      }));
    });
    testWidgets('$design: no experiment for guest or non-owner', (tester) async {
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        await open(tester, design, null);
        expect(panel, findsNothing);
        await open(tester, design, 'visitor');
        expect(panel, findsNothing);
        expect(requests.where((r) => r.url.path.startsWith(path)), isEmpty);
        expect(requests.where((r) => r.method == 'POST'), isEmpty);
      }, () => MockClient((request) async {
        requests.add(request);
        return http.Response('', request.url.path == '/v1/admin/ai-expenses' ? 403 : 404);
      }));
    });
  }

  testWidgets('expense owner still needs experiment-specific backend permission', (tester) async {
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      await open(tester, 'glass', 'owner');
      expect(panel, findsNothing);
      expect(requests.where((r) => r.url.path == path && r.method == 'GET'), isNotEmpty);
      expect(requests.where((r) => r.method == 'POST'), isEmpty);
    }, () => MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v1/admin/ai-expenses') return expenseResponse(request);
      if (request.url.path == path) return http.Response('', 403);
      return http.Response('', 404);
    }));
  });

  testWidgets('disabled capability shows status but cannot dispatch', (tester) async {
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      await open(tester, 'classic', 'owner');
      await tapVisible(tester, panel);
      expect(find.textContaining('Выключен · 0 ₽ из 5 ₽'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(start(id)).onPressed, isNull);
      expect(requests.where((r) => r.method == 'POST'), isEmpty);
    }, () => MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v1/admin/ai-expenses') return expenseResponse(request);
      if (request.url.path == path) return expenses.jsonResponse(status(enabled: false));
      return http.Response('', 404);
    }));
  });

  for (final outcome in ['409', 'network']) {
    testWidgets('unknown $outcome response cannot be retried after refresh or settings reopen', (tester) async {
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        await open(tester, 'glass', 'owner');
        await tapVisible(tester, panel);
        await tapVisible(tester, start(id));
        await tester.tap(find.text('Подтвердить · 1 ₽'));
        await tester.pumpAndSettle();
        expect(requests.where((r) => r.method == 'POST'), hasLength(1));
        expect(tester.widget<OutlinedButton>(start(id)).onPressed, isNull);
        expect(tester.widget<OutlinedButton>(start(other)).onPressed, isNull);
        expect(find.text('Исход неизвестен · повтор запрещён'), findsOneWidget);
        await tapVisible(tester, find.byKey(const ValueKey('msk-photo-refresh')));
        expect(requests.where((r) => r.method == 'POST'), hasLength(1));
        expect((await SharedPreferences.getInstance()).getString(mskPhotoPendingKey), id);
        await returnToSettingsRoot(tester);
        await tester.tap(find.text('Поиск').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Настройки').last);
        await tester.pumpAndSettle();
        await openCompactSettingsSection(tester, 'experiments');
        if (start(id).evaluate().isEmpty) await tapVisible(tester, panel);
        expect(tester.widget<OutlinedButton>(start(id)).onPressed, isNull);
        expect(tester.widget<OutlinedButton>(start(other)).onPressed, isNull);
        expect(requests.where((r) => r.method == 'POST'), hasLength(1));
        expect(tester.takeException(), isNull);
      }, () => MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/v1/admin/ai-expenses') return expenseResponse(request);
        if (request.url.path == path && request.method == 'GET') return expenses.jsonResponse(status());
        if (request.url.path == '$path/$id/1' && request.method == 'POST') {
          if (outcome == 'network') throw http.ClientException('unknown transport');
          return http.Response('', 409);
        }
        return http.Response('', 404);
      }));
    });
  }
}
