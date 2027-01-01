import 'package:steriaf/ui/widgets/press_feedback.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/api/owner_http.dart' show OwnerAccessTransport;
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/house_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/ui/glass/glass_architect_page.dart';
import 'package:steriaf/ui/pages/architect_page.dart';
import 'package:steriaf/ui/widgets/architect_biography.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';

import 'launch.dart';

const _json = {'content-type': 'application/json; charset=utf-8'};

final _ready = http.Response.bytes(
  utf8.encode(
    json.encode({
      'full_name': 'Огюст Монферран',
      'years': '1786–1858',
      'text': 'Архитектор родом из Франции.',
      'sources': ['https://www.a.example/page', 'javascript:alert(1)'],
    }),
  ),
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
  () => MockClient(
    (request) async => switch (request.url.path) {
      '/v1/auth' => http.Response('{"providers":["yandex"]}', 200),
      '/v1/architect' => http.Response.bytes(
        utf8.encode(json.encode({'works': works})),
        200,
        headers: _json,
      ),
      '/v1/architect/biography' =>
        request.method == 'POST' ? post!(request) : get(),
      _ => http.Response('', 404),
    },
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final status in [200, 204, 202]) {
    final ready = status == 200;
    testWidgets(
      'public stored biography status=$status never offers a new job',
      (tester) async {
        final account = AccountCubit();
        final policy = OwnerAccessTransport(
          origin: Uri.parse(HouseRepository.baseUrl),
          currentSession: () => 'guest-test',
          onDenied: () {},
        );
        OwnerAccessTransport.active = policy;
        expect(policy.confirmGuest('guest-test'), isTrue);
        final requests = <http.Request>[];
        addTearDown(() async {
          policy.revoke();
          OwnerAccessTransport.active = null;
          await account.close();
        });
        await http.runWithClient(
          () async {
            await tester.pumpWidget(
              BlocProvider.value(
                value: account,
                child: MaterialApp(
                  home: Scaffold(
                    body: ArchitectBiography(
                      architect: 'Fixture',
                      house: null,
                      frame: (child) => child,
                      color: Colors.black,
                      secondary: Colors.grey,
                      accent: Colors.blue,
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              find.text(
                ready ? 'Архитектор родом из Франции.' : 'Биографии пока нет.',
              ),
              findsOneWidget,
            );
            await tester.pump(const Duration(seconds: 15));
            await tester.pumpAndSettle();
            expect(requests, hasLength(1));
            expect(find.text('Найти биографию'), findsNothing);
            expect(
              requests.every(
                (r) =>
                    r.method == 'GET' &&
                    r.headers['Authorization'] == 'Bearer guest-test',
              ),
              isTrue,
            );
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();
          },
          () => MockClient((r) async {
            requests.add(r);
            return ready ? _ready : http.Response('', status);
          }),
        );
      },
    );
  }

  testWidgets('A finished biography is shown with its sources', (tester) async {
    await _open(
      tester,
      get: () => _ready,
      then: () async {
        await tester.pumpAndSettle();
        expect(find.byType(GlassArchitectPage), findsOneWidget);
        expect(find.text('Огюст Монферран'), findsOneWidget);
        expect(find.text('1786–1858'), findsOneWidget);
        expect(find.textContaining('Собрано ИИ'), findsOneWidget);
        await tester.tap(find.text('Источники'));
        await tester.pumpAndSettle();
        expect(find.text('a.example'), findsOneWidget);
        final link = find.ancestor(
          of: find.text('a.example'),
          matching: find.byType(SteriaPressable),
        );
        expect(tester.getSize(link).height, greaterThanOrEqualTo(44));
        expect(tester.getSize(link).width, greaterThanOrEqualTo(44));
        expect(tester.widget<SteriaPressable>(link).link, isTrue);
        expect(find.byType(SteriaPressable), findsOneWidget);
      },
    );
  });

  for (final design in ['glass', 'classic']) {
    testWidgets('$design: biography and the only work are visible', (
      tester,
    ) async {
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
          await tester.tap(find.text('Источники'));
          await tester.pumpAndSettle();
          final link = find.ancestor(
            of: find.text('a.example'),
            matching: find.byType(SteriaPressable),
          );
          expect(tester.getSize(link).height, greaterThanOrEqualTo(44));
          expect(tester.getSize(link).width, greaterThanOrEqualTo(44));
          Navigator.of(tester.element(find.text('a.example'))).pop();
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.text('Единственная работа'),
            150,
          );
          expect(find.text('Зданий в базе: 1'), findsOneWidget);
          expect(find.text('Единственная работа'), findsOneWidget);
        },
      );
    });
  }

  testWidgets('A signed-in visitor explicitly starts a new biography once', (
    tester,
  ) async {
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
        expect(started, isEmpty);
        expect(find.byType(ResearchDesk), findsNothing);
        await tester.ensureVisible(find.text('Найти биографию'));
        await tester.tap(find.text('Найти биографию'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Ищу сведения об архитекторе'), findsOneWidget);
        expect(find.byType(ResearchDesk), findsOneWidget);
        await tester.pump(const Duration(seconds: 3));
        answer = _ready;
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(find.text('Архитектор родом из Франции.'), findsOneWidget);
        expect(started.single.headers['Authorization'], 'Bearer s1');
        expect(started.single.headers['X-Steria-Intent'], 'explicit-search');
      },
    );
  });

  testWidgets('Others are asked to sign in without POST', (tester) async {
    var posts = 0;
    await _open(
      tester,
      get: () => http.Response('', 204),
      post: (_) {
        posts++;
        return http.Response('{}', 401);
      },
      then: () async {
        await tester.pumpAndSettle();
        expect(find.text('Войти через Яндекс'), findsOneWidget);
        expect(posts, 0);
      },
    );
  });

  for (final (status, reason, message) in [
    (428, 'explicit_intent_required', 'Сервер не подтвердил явный запуск'),
    (429, 'night_experiment_active', 'Поиск временно приостановлен'),
    (429, 'daily_limit', 'Лимит поиска исчерпан'),
    (502, 'provider_failed', 'Не удалось подтвердить состояние биографии'),
  ]) {
    testWidgets('Biography response $status $reason never resubmits', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'account.session': 's1',
        'appearance.design': 'classic',
      });
      final posts = <http.Request>[];
      var gets = 0;
      await _open(
        tester,
        width: 390,
        get: () {
          gets++;
          return http.Response('', 204);
        },
        post: (request) {
          posts.add(request);
          return http.Response(
            json.encode({'reason': reason, 'raw': 'secret'}),
            status,
          );
        },
        then: () async {
          expect(posts, isEmpty);
          expect(gets, 1);
          await tester.ensureVisible(find.text('Найти биографию'));
          await tester.tap(find.text('Найти биографию'));
          await tester.pumpAndSettle();
          expect(posts, hasLength(1));
          expect(posts.single.headers['X-Steria-Intent'], 'explicit-search');
          expect(find.textContaining(message), findsOneWidget);
          expect(find.textContaining('secret'), findsNothing);
          expect(find.text('Найти биографию'), findsNothing);
          await tester.pump(const Duration(seconds: 12));
          expect(posts, hasLength(1));
          expect(gets, 1);
          await tester.ensureVisible(find.text('Проверить состояние'));
          await tester.tap(find.text('Проверить состояние'));
          await tester.pumpAndSettle();
          expect(posts, hasLength(1));
          expect(gets, 2);
          expect(
            find.text('Найти биографию'),
            status == 502 ? findsNothing : findsOneWidget,
          );
        },
      );
    });
  }

  testWidgets(
    'Explicit unavailable biography explains the result without another POST',
    (tester) async {
      SharedPreferences.setMockInitialValues({'account.session': 's1'});
      var posts = 0;
      await _open(
        tester,
        get: () => http.Response('', 204),
        post: (_) {
          posts++;
          return http.Response('', 404);
        },
        then: () async {
          expect(posts, 0);
          await tester.ensureVisible(find.text('Найти биографию'));
          await tester.tap(find.text('Найти биографию'));
          await tester.pumpAndSettle();
          expect(
            find.text('Биография для этого имени недоступна.'),
            findsOneWidget,
          );
          expect(posts, 1);
          expect(find.text('Найти биографию'), findsNothing);
        },
      );
    },
  );
  testWidgets(
    'Without a biography the architect heading and honest empty state remain',
    (tester) async {
      await _open(
        tester,
        get: () => http.Response('{}', 404),
        then: () async {
          await tester.pumpAndSettle();
          expect(find.text('Монферран О.'), findsOneWidget);
          expect(find.text('Биографии пока нет.'), findsOneWidget);
          expect(find.text('1786–1858'), findsNothing);
        },
      );
    },
  );

  testWidgets('A failed biography read can only check status', (tester) async {
    var answer = http.Response('{}', 502);
    await _open(
      tester,
      get: () => answer,
      then: () async {
        await tester.pumpAndSettle();
        answer = _ready;
        await tester.tap(find.text('Проверить состояние'));
        await tester.pumpAndSettle();
        expect(find.text('Огюст Монферран'), findsOneWidget);
      },
    );
  });
}
