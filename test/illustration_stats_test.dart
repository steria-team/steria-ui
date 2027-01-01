import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'settings_navigation.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/ui/widgets/illustration_stats.dart';

import 'launch.dart';

const _stats = {
  'drawn': 41,
  'failed': 3,
  'drawn_today': 7,
  'left_today': 13,
  'per_day': 20,
};

const _owner = {
  'spent_usd': 1.234,
  'since': '2026-12-30',
  'notes': [
    {
      'at': '2026-12-30T10:00:00Z',
      'address': 'Невский, 28',
      'problems': ['поиск фото: 403 Forbidden'],
    },
  ],
};

/// The session «owner» belongs to the owner.
http.Client _backend({int status = 200}) => MockClient((request) async {
  if (request.url.path != '/v1/illustrations/stats') {
    return http.Response(
      '{}',
      request.url.path == '/v1/illustrations/problems' ? 404 : 500,
    );
  }
  final owner = request.headers['Authorization'] == 'Bearer owner';
  return http.Response.bytes(
    utf8.encode(json.encode({..._stats, if (owner) 'owner': _owner})),
    status,
    headers: {'content-type': 'application/json'},
  );
});

void main() {
  Future<void> open(WidgetTester tester, String design, String? session) async {
    SharedPreferences.setMockInitialValues({
      'appearance.design': design,
      'account.session': ?session,
    });
    await launch(tester, width: 600);
    await tester.tap(find.text('Настройки').last);
    await tester.pumpAndSettle();
    if (session != null) await openCompactSettingsSection(tester, 'drawing-stats');
  }

  for (final design in ['glass', 'classic']) {
    testWidgets('$design: only the owner sees the costs and the problems', (
      tester,
    ) async {
      await http.runWithClient(() async {
        await open(tester, design, 'owner');
        final problems = find.text(illustrationNotesTitle);
        await tester.scrollUntilVisible(
          problems,
          100,
          scrollable: find.byType(Scrollable).hitTestable().first,
        );
        expect(find.textContaining('41'), findsOneWidget);
        expect(find.textContaining('из 20 на всех'), findsOneWidget);
        expect(find.textContaining(r'≈ $1.23'), findsOneWidget);
        await tester.ensureVisible(problems);
        await tester.pumpAndSettle();
        await tester.tap(problems);
        await tester.pumpAndSettle();
        expect(find.text('поиск фото: 403 Forbidden'), findsOneWidget);
      }, _backend);
    });

    testWidgets('$design: a visitor sees only the numbers', (tester) async {
      await http.runWithClient(() async {
        await open(tester, design, null);
        if (design == 'glass') {
          expect(find.byKey(const ValueKey('settings-open-management')), findsNothing);
          expect(find.textContaining('41'), findsNothing);
          expect(find.text(illustrationNotesTitle), findsNothing);
          return;
        }
        await tester.scrollUntilVisible(
          find.textContaining('41'),
          100,
          scrollable: find.byType(Scrollable).hitTestable().first,
        );
        expect(find.textContaining('Расходы'), findsNothing);
        expect(find.text(illustrationNotesTitle), findsNothing);
      }, _backend);
    });
  }

  testWidgets('Says nothing when the backend does not draw', (tester) async {
    await http.runWithClient(() async {
      await open(tester, 'classic', null);
      expect(find.textContaining('Нарисовано'), findsNothing);
      expect(find.textContaining('Статистика'), findsNothing);
    }, () => _backend(status: 404));
  });

  testWidgets('Glass logs retain legacy drawing notes on an older backend', (tester) async {
    await http.runWithClient(() async {
      await open(tester, 'glass', 'owner');
      await returnToSettingsRoot(tester);
      await openCompactSettingsSection(tester, 'logs');
      await tapSettingsItem(tester, find.text(illustrationNotesTitle));
      expect(find.text('поиск фото: 403 Forbidden'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, _backend);
  });
}
