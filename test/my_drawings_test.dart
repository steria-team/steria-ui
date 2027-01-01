import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/my_drawings.dart';

import 'launch.dart';

Map<String, Object?> _drawing(String name, String status, {String? stage}) => {
      'house': {
        'r_name': name,
        'r_adress': 'Улица, дом 1',
        'illustration': '/v1/illustration/$name?v=2',
      },
      'status': status,
      'stage': ?stage,
      'at': '2026-12-30T10:00:00Z',
    };

void main() {
  /// Opens the settings; the backend gives the [answers] one after another and
  /// repeats the last. A null answer means that the session has ended.
  Future<void> open(
    WidgetTester tester,
    String design,
    List<List<Object>?> answers,
    Future<void> Function(List<String?> sessions) body, {
    String? session = 's',
  }) async {
    SharedPreferences.setMockInitialValues({
      'appearance.design': design,
      'account.session': ?session,
    });
    final sessions = <String?>[];
    await http.runWithClient(() async {
      await launch(tester, width: 600);
      await tester.tap(find.text('Настройки').last);
      await tester.pumpAndSettle();
      await body(sessions);
      // Stops the timer.
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((request) async {
      if (request.url.path != '/v1/illustrations/mine') {
        return http.Response('{}', 500);
      }
      final answer = answers[sessions.length.clamp(0, answers.length - 1)];
      sessions.add(request.headers['Authorization']);
      return http.Response.bytes(
        utf8.encode(json.encode({'drawings': answer})),
        answer == null ? 401 : 200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }));
  }

  Future<void> tapTitle(WidgetTester tester) async {
    final item = find.text(myDrawingsTitle);
    await tester.ensureVisible(item);
    await tester.pumpAndSettle();
    await tester.tap(item);
    await tester.pumpAndSettle();
  }

  for (final design in ['glass', 'classic']) {
    testWidgets('$design: shows the progress until all is drawn',
        (tester) async {
      await open(tester, design, [
        [
          _drawing('Новый', 'drawing', stage: 'studying'),
          _drawing('Старый', 'failed'),
          _drawing('Пустой', 'unknown'),
        ],
        [_drawing('Новый', 'ready')],
      ], (sessions) async {
        await tapTitle(tester);
        expect(sessions, ['Bearer s']);
        expect(find.textContaining('шаг 3 из 5'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        expect(find.textContaining('Не получилось.'), findsOneWidget);
        expect(find.textContaining('слишком мало известно'), findsOneWidget);

        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(find.textContaining('Готов · '), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        // Nothing to wait for.
        await tester.pump(const Duration(seconds: 9));
        expect(sessions, hasLength(2));

        await tester.tap(find.text('Новый'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(HousePicture), findsOneWidget);
        expect(sessions, hasLength(2));
      });
    });
  }

  testWidgets('An ended session asks to sign in', (tester) async {
    await open(tester, 'glass', [null], (sessions) async {
      await tapTitle(tester);
      expect(find.textContaining('Войдите в настройках'), findsOneWidget);
    });
  });

  testWidgets('Without a session drawings lead to account without reading private data', (tester) async {
    await open(tester, 'glass', [[]], (sessions) async {
      expect(find.text(myDrawingsTitle), findsOneWidget);
      await tapTitle(tester);
      expect(find.text('Вход сейчас недоступен. Попробуйте позже.'), findsOneWidget);
      expect(sessions, isEmpty);
    }, session: null);
  });
}
