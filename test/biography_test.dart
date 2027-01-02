import 'package:steriaf/ui/widgets/press_feedback.dart';

import 'dart:convert';
import 'dart:async';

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
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/pages/architect_page.dart';
import 'package:steriaf/ui/widgets/architect_biography.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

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

  for (final glass in [true, false]) {
    for (final status in [200, 204]) {
      testWidgets(
        '$glass guest stored biography stays loading until its GET completes with $status',
        (tester) async {
          final account = AccountCubit();
          final policy = OwnerAccessTransport(
            origin: Uri.parse(HouseRepository.baseUrl),
            currentSession: () => 'guest-test',
            onDenied: () {},
          );
          OwnerAccessTransport.active = policy;
          expect(policy.confirmGuest('guest-test'), isTrue);
          addTearDown(() async {
            policy.revoke();
            OwnerAccessTransport.active = null;
            await account.close();
          });
          final response = Completer<http.Response>();
          final requests = <http.Request>[];
          await http.runWithClient(
            () async {
              await tester.pumpWidget(
                BlocProvider.value(
                  value: account,
                  child: MaterialApp(
                    theme: glass
                        ? glassThemeData(Brightness.dark)
                        : ThemeData.dark(),
                    home: Scaffold(
                      body: SingleChildScrollView(
                        child: ArchitectBiography(
                          architect: 'Fixture',
                          house: null,
                          frame: (child) => child,
                          color: Colors.white,
                          secondary: Colors.grey,
                          accent: Colors.blue,
                          detailPresentation: true,
                          eyebrow: 'Санкт-Петербург',
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pump(const Duration(seconds: 7));
              expect(find.text('Fixture'), findsOneWidget);
              expect(find.text('Загружаем биографию'), findsOneWidget);
              expect(find.text('Биографии пока нет.'), findsNothing);
              expect(find.text('Найти биографию'), findsNothing);
              expect(find.byType(ResearchDesk), findsNothing);
              expect(requests, hasLength(1));
              response.complete(
                status == 200 ? _ready : http.Response('', status),
              );
              await tester.pumpAndSettle();
              expect(find.text('Загружаем биографию'), findsNothing);
              expect(
                find.text(
                  status == 200
                      ? 'Архитектор родом из Франции.'
                      : 'Биографии пока нет.',
                ),
                findsOneWidget,
              );
              await tester.pump(const Duration(seconds: 15));
              await tester.pumpAndSettle();
              expect(requests, hasLength(1));
              expect(
                requests.every(
                  (request) =>
                      request.method == 'GET' &&
                      request.headers['Authorization'] == 'Bearer guest-test',
                ),
                isTrue,
              );
              expect(find.text('Найти биографию'), findsNothing);
              expect(find.byType(ResearchDesk), findsNothing);
              expect(tester.takeException(), isNull);
              await tester.pumpWidget(const SizedBox.shrink());
            },
            () => MockClient((request) async {
              requests.add(request);
              return response.future;
            }),
          );
        },
      );
    }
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

  testWidgets(
    'a legacy biography source opens only its vetted exact URL without starting research',
    (tester) async {
      final launcher = _BiographySourceLauncher(),
          oldLauncher = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = oldLauncher);
      final account = AccountCubit();
      addTearDown(account.close);
      final requests = <http.Request>[];
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            BlocProvider.value(
              value: account,
              child: MaterialApp(
                home: Scaffold(
                  body: ArchitectBiography(
                    architect: 'Монферран О.',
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
          expect(find.textContaining('javascript:'), findsNothing);
          await tester.tap(find.text('a.example'));
          await tester.pumpAndSettle();
          expect(launcher.urls, ['https://www.a.example/page']);
          expect(requests, hasLength(1));
          expect(requests.single.method, 'GET');
        },
        () => MockClient((r) async {
          requests.add(r);
          return _ready;
        }),
      );
    },
  );

  testWidgets(
    'replacement biography read gate detaches the previous host and rejects an old architect reply',
    (tester) async {
      final firstGate = ValueNotifier(true), nextGate = ValueNotifier(false);
      addTearDown(firstGate.dispose);
      addTearDown(nextGate.dispose);
      final account = AccountCubit();
      addTearDown(account.close);
      final first = Completer<http.Response>(),
          late = Completer<http.Response>();
      final requests = <http.Request>[];
      var gate = firstGate, architect = 'Первый архитектор';
      late StateSetter change;
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            BlocProvider.value(
              value: account,
              child: MaterialApp(
                home: MediaQuery(
                  data: const MediaQueryData(disableAnimations: true),
                  child: Scaffold(
                    body: StatefulBuilder(
                      builder: (context, setState) {
                        change = setState;
                        return ArchitectBiography(
                          key: const ValueKey('retained-biography'),
                          architect: architect,
                          house: null,
                          readGate: gate,
                          detailPresentation: true,
                          frame: (child) => child,
                          color: Colors.black,
                          secondary: Colors.grey,
                          accent: Colors.blue,
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          final retained = tester.state(find.byType(ArchitectBiography));
          expect(requests, hasLength(1));
          firstGate.value = false;
          change(() => gate = nextGate);
          await tester.pump();
          firstGate.value = true;
          await tester.pump(const Duration(seconds: 4));
          expect(
            requests,
            hasLength(1),
            reason: 'The detached gate cannot resume the current host',
          );
          nextGate.value = true;
          await tester.pump();
          expect(
            requests,
            hasLength(1),
            reason: 'Returning while a GET is pending never duplicates it',
          );
          first.complete(http.Response('', 202));
          await tester.pump();
          await tester.pump();
          expect(find.byType(ResearchDesk), findsOneWidget);
          nextGate.value = false;
          firstGate.value = false;
          firstGate.value = true;
          await tester.pump(const Duration(seconds: 4));
          expect(requests, hasLength(1));
          nextGate.value = true;
          await tester.pump();
          await tester.pump();
          expect(requests, hasLength(2));
          change(() => architect = 'Второй архитектор');
          await tester.pump();
          await tester.pump();
          expect(requests, hasLength(3));
          expect(find.text('Подтверждённое второе имя'), findsOneWidget);
          late.complete(_ready);
          await tester.pumpAndSettle();
          expect(tester.state(find.byType(ArchitectBiography)), same(retained));
          expect(find.text('Подтверждённое второе имя'), findsOneWidget);
          expect(find.text('Огюст Монферран'), findsNothing);
          expect(requests.map((r) => r.url.queryParameters['name']), [
            'Первый архитектор',
            'Первый архитектор',
            'Второй архитектор',
          ]);
          expect(requests.every((r) => r.method == 'GET'), isTrue);
          await tester.pump(const Duration(seconds: 10));
          expect(requests, hasLength(3));
          expect(tester.takeException(), isNull);
        },
        () => MockClient((r) async {
          requests.add(r);
          if (requests.length == 1) return first.future;
          if (requests.length == 2) return late.future;
          return http.Response.bytes(
            utf8.encode(
              json.encode({
                'full_name': 'Подтверждённое второе имя',
                'text': 'Другая биография',
                'sources': [],
              }),
            ),
            200,
            headers: _json,
          );
        }),
      );
    },
  );
}

class _BiographySourceLauncher extends UrlLauncherPlatform {
  final urls = <String>[];
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    urls.add(url);
    return true;
  }
}
