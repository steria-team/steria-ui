import 'package:steriaf/ui/widgets/press_feedback.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';
import 'package:steriaf/main.dart' show SteriaApp;

import 'launch.dart';
import 'building_detail_navigation.dart';

import 'purpose_view.dart';

const _path = '/v1/purpose/0a1b';

/// Shows a building with a backend that gives the [answers], a status or the
/// found purpose, one after another and repeats the last.
Future<void> _show(
  WidgetTester tester,
  Map<String, dynamic> house,
  List<Object> answers,
  Future<void> Function(List<String> requests) body, {
  bool signedIn = false,
}) async {
  SharedPreferences.setMockInitialValues({
    if (signedIn) 'account.session': 'secret',
  });
  final requests = <String>[];
  final client = MockClient((request) async {
    if (request.url.path == '/v1/auth') {
      return http.Response('{"providers":["yandex"]}', 200);
    }
    final answer = answers[requests.length.clamp(0, answers.length - 1)];
    expect(
      request.headers['X-Steria-Intent'],
      request.method == 'POST' ? 'explicit-search' : null,
    );
    requests.add(
      [
        request.method,
        request.url.path,
        ?request.headers['Authorization'],
      ].join(' '),
    );
    return switch (answer) {
      final http.Response response => response,
      final int status => http.Response('', status),
      _ => http.Response.bytes(
        utf8.encode(json.encode(answer)),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    };
  });
  await http.runWithClient(() async {
    final account = await AccountCubit.load();
    await account.start(Uri.parse('http://localhost/'));
    await tester.pumpWidget(
      BlocProvider.value(
        value: account,
        child: MaterialApp(
          home: Scaffold(
            body: purposeView(
              HouseData.fromJson({'r_adress': 'Улица, 1', ...house}),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await body(requests);
    await tester.pumpWidget(const SizedBox());
  }, () => client);
}

void main() {
  testWidgets('Both purposes are shown without asking', (tester) async {
    await _show(
      tester,
      {
        'purpose': {'now': 'Школа', 'was': 'Приют'},
      },
      [500],
      (requests) async {
        expect(find.text('Школа'), findsOneWidget);
        expect(find.text('Изначально: приют'), findsOneWidget);
        expect(find.textContaining('ИИ'), findsNothing);
        expect(requests, isEmpty);
      },
    );
  });

  testWidgets('Signed-in visitor explicitly starts purpose once, GET polls', (
    tester,
  ) async {
    await _show(
      tester,
      {
        'purpose': {'was': 'Доходный дом'},
        'purpose_url': _path,
      },
      [
        204,
        202,
        202,
        {
          'now': 'Жилой дом',
          'was': 'Доходный дом',
          'ai': true,
          'sources': ['https://www.citywalls.ru/house1.html', 'javascript:x'],
        },
      ],
      signedIn: true,
      (requests) async {
        expect(find.text('Доходный дом'), findsOneWidget);
        expect(requests, ['GET $_path']);
        expect(find.byType(ResearchDesk), findsNothing);
        await tester.tap(find.text('Найти назначение'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Ищу назначение здания'), findsOneWidget);
        for (var i = 0; i < 2; i++) {
          await tester.pump(const Duration(seconds: 3));
          await tester.pump();
        }
        await tester.pump();
        expect(find.text('Жилой дом'), findsOneWidget);
        expect(find.text('Собрано ИИ'), findsOneWidget);
        expect(find.text('citywalls.ru'), findsOneWidget);
        final link = find.ancestor(
          of: find.text('citywalls.ru'),
          matching: find.byType(SteriaPressable),
        );
        expect(link, findsOneWidget);
        expect(tester.getSize(link).height, greaterThanOrEqualTo(44));
        expect(tester.getSize(link).width, greaterThanOrEqualTo(44));
        expect(tester.widget<SteriaPressable>(link).link, isTrue);
        await tester.pump(const Duration(seconds: 10));
        expect(requests, [
          'GET $_path',
          'POST $_path Bearer secret',
          'GET $_path',
          'GET $_path',
        ]);
      },
    );
  });

  testWidgets('A guest does not start a search', (tester) async {
    await _show(tester, {'purpose_url': _path}, [204], (requests) async {
      expect(find.text('Пока неизвестно'), findsOneWidget);
      expect(find.textContaining('Войдите'), findsOneWidget);
      expect(requests, ['GET $_path']);
    });
  });

  testWidgets('A disabled legacy purpose search is explicit and read-only', (
    tester,
  ) async {
    await _show(tester, {'purpose_url': _path}, [404], signedIn: true, (
      requests,
    ) async {
      expect(
        find.textContaining('Поиск назначения для этого здания недоступен'),
        findsOneWidget,
      );
      expect(find.text('Найти назначение'), findsNothing);
      expect(requests, ['GET $_path']);
    });
  });
  for (final (status, reason, message) in [
    (428, 'explicit_intent_required', 'Сервер не подтвердил явный запуск'),
    (429, 'night_experiment_active', 'Поиск временно приостановлен'),
    (429, 'daily_limit', 'Лимит поиска исчерпан'),
    (502, 'provider_failed', 'Не удалось подтвердить состояние поиска'),
  ]) {
    testWidgets('Explicit purpose response $status $reason never resubmits', (
      tester,
    ) async {
      await _show(
        tester,
        {'purpose_url': _path},
        [
          204,
          http.Response(
            json.encode({'reason': reason, 'raw': 'secret'}),
            status,
          ),
          204,
        ],
        signedIn: true,
        (requests) async {
          expect(requests, ['GET $_path']);
          await tester.tap(find.text('Найти назначение'));
          await tester.pumpAndSettle();
          expect(find.textContaining(message), findsOneWidget);
          expect(find.textContaining('secret'), findsNothing);
          expect(find.text('Найти назначение'), findsNothing);
          await tester.pump(const Duration(seconds: 12));
          expect(requests, ['GET $_path', 'POST $_path Bearer secret']);
          await tester.tap(find.text('Проверить состояние'));
          await tester.pumpAndSettle();
          expect(
            find.text('Найти назначение'),
            status == 502 ? findsNothing : findsOneWidget,
          );
          expect(requests, [
            'GET $_path',
            'POST $_path Bearer secret',
            'GET $_path',
          ]);
        },
      );
    });
  }

  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design actual Lakhta card opens and reopens with purpose GET only',
      (tester) async {
        const path = '/v1/purpose/ed4da3b9acde8aac';
        const address = 'Лахтинский проспект, 2, корпус 3';
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'account.session': 'signed',
        });
        final calls = <http.Request>[];
        final raw = {
          'r_name': 'Лахта-центр',
          'r_adress': address,
          'r_architect': 'RMJM, Горпроект',
          'lat': 59.987536,
          'lon': 30.176021,
          'purpose_url': path,
          'building_facts': {
            'purpose': {'confidence': 'unknown'},
            'original_purpose': {'confidence': 'unknown'},
          },
        };
        await http.runWithClient(
          () async {
            await launch(tester, width: design == 'glass' ? 320 : 390);
            final bloc = tester
                .element(find.byType(SteriaApp))
                .read<HouseBloc>();
            for (var i = 0; i < 2; i++) {
              bloc.add(SearchHouseEvent(address));
              await tester.pumpAndSettle();
              await openBuildingSupplement(tester);
              final action = find.text('Найти назначение');
              if (action.evaluate().isEmpty)
                await tester.scrollUntilVisible(
                  action,
                  160,
                  scrollable: find.byType(Scrollable).last,
                );
              expect(action, findsOneWidget);
              expect(
                calls.where((r) => r.url.path == path && r.method == 'GET'),
                hasLength(i + 1),
              );
              expect(calls.where((r) => r.method == 'POST'), isEmpty);
              await closeBuildingSupplement(tester);
              await tester.tap(
                find.byKey(const ValueKey('building-sheet-back')),
              );
              await tester.pumpAndSettle();
            }
            expect(
              calls
                  .where((r) => r.url.path == path)
                  .every((r) => r.headers['X-Steria-Intent'] == null),
              true,
            );
          },
          () => MockClient((r) async {
            calls.add(r);
            if (r.url.path == '/v1/house')
              return http.Response.bytes(
                utf8.encode(json.encode(raw)),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            if (r.url.path == path) return http.Response('', 204);
            return http.Response('', 404);
          }),
        );
      },
    );
  }

  for (final design in ['glass', 'classic']) {
    testWidgets('The card has the purpose, $design', (tester) async {
      SharedPreferences.setMockInitialValues({'appearance.design': design});
      await launch(tester, width: 600);
      await tester.tap(find.text('Исаакиевский собор'));
      await tester.pumpAndSettle();
      expect(find.text('Музей и действующий храм'), findsOneWidget);
      expect(find.text('Изначально: собор'), findsOneWidget);
    });
  }
}
