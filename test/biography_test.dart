import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/ui/glass/glass_architect_page.dart';
import 'package:steriaf/ui/pages/architect_page.dart';
import 'package:steriaf/ui/widgets/architect_biography.dart';

import 'launch.dart';

const _json = {'content-type': 'application/json; charset=utf-8'};

final _ready = http.Response.bytes(
  utf8.encode(json.encode({
    'full_name': 'Огюст Монферран',
    'years': '1786–1858',
    'text': 'Архитектор родом из Франции.',
    'sources': ['https://www.a.example/page', 'javascript:alert(1)'],
  })),
  200,
  headers: _json,
);

/// Opens the page of an architect with a backend that answers a GET and a POST
/// about the biography.
Future<void> _open(
  WidgetTester tester, {
  required http.Response Function() get,
  http.Response Function(http.Request request)? post,
  double width = 390,
  List<Map<String, dynamic>> works = const [],
  required Future<void> Function() then,
}) => http.runWithClient(
  () async {
    await launch(tester, width: width);
    await tester.tap(find.text('Исаакиевский собор'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Монферран О.'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Монферран О.'));
    // The indicators never stop.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await then();
  },
  () => MockClient((request) async => switch (request.url.path) {
    '/v1/auth' => http.Response('{"providers":["yandex"]}', 200),
    '/v1/architect' => http.Response.bytes(
      utf8.encode(json.encode({'works': works})),
      200,
      headers: _json,
    ),
    '/v1/architect/biography' =>
      request.method == 'POST' ? post!(request) : get(),
    _ => http.Response('', 404),
  }),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('A finished biography is shown with its sources', (tester) async {
    await _open(tester, get: () => _ready, then: () async {
      await tester.pumpAndSettle();
      expect(find.byType(GlassArchitectPage), findsOneWidget);
      expect(find.text('Огюст Монферран'), findsOneWidget);
      expect(find.text('1786–1858'), findsOneWidget);
      expect(find.textContaining('Собрано ИИ'), findsOneWidget);
      expect(find.text('a.example'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ArchitectBiography),
          matching: find.byType(InkWell),
        ),
        findsOneWidget,
      );
    });
  });

  for (final design in ['glass', 'classic']) {
    testWidgets('$design: biography and the only work are visible', (tester) async {
      SharedPreferences.setMockInitialValues({'appearance.design': design});
      await _open(
        tester,
        width: design == 'classic' ? 600 : 390,
        works: [
          {
            'r_name': 'Единственная работа',
            'r_adress': 'г.Санкт-Петербург, Улица, дом 1, литера А',
            'r_architect': 'Монферран О.',
          },
        ],
        get: () => _ready,
        then: () async {
          await tester.pumpAndSettle();
          expect(find.text('Архитектор родом из Франции.'), findsOneWidget);
          await tester.scrollUntilVisible(find.text('Единственная работа'), 150);
          expect(find.text('Зданий в базе: 1'), findsOneWidget);
          expect(find.text('Единственная работа'), findsOneWidget);
        },
      );
    });
  }

  testWidgets('A signed-in visitor starts a new one once', (tester) async {
    SharedPreferences.setMockInitialValues({
      'account.session': 's1',
      'appearance.design': 'classic',
    });
    var answer = http.Response('', 204);
    final started = <http.Request>[];
    await _open(
      tester,
      width: 600,
      get: () => answer,
      post: (request) {
        started.add(request);
        return answer = http.Response('{"status":"writing"}', 202);
      },
      then: () async {
        expect(find.byType(ArchitectPage), findsOneWidget);
        expect(find.textContaining('ИИ ищет сведения'), findsOneWidget);
        expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
        await tester.pump(const Duration(seconds: 3));
        answer = _ready;
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(find.text('Архитектор родом из Франции.'), findsOneWidget);
        expect(started.single.headers['Authorization'], 'Bearer s1');
      },
    );
  });

  testWidgets('Others are asked to sign in', (tester) async {
    await _open(
      tester,
      get: () => http.Response('', 204),
      post: (_) => http.Response('{}', 401),
      then: () async {
        await tester.pumpAndSettle();
        expect(find.text('Войти через Яндекс'), findsOneWidget);
      },
    );
  });

  testWidgets('Without a biography there is no pane', (tester) async {
    await _open(tester, get: () => http.Response('{}', 404), then: () async {
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(ArchitectBiography)).height, 0);
    });
  });

  testWidgets('A failure can be repeated', (tester) async {
    var answer = http.Response('{}', 502);
    await _open(tester, get: () => answer, then: () async {
      await tester.pumpAndSettle();
      answer = _ready;
      await tester.tap(find.textContaining('Повторить'));
      await tester.pumpAndSettle();
      expect(find.text('Огюст Монферран'), findsOneWidget);
    });
  });
}
