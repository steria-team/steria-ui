import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/house_purpose.dart';

import 'launch.dart';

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
    requests.add(
      [
        request.method,
        request.url.path,
        ?request.headers['Authorization'],
      ].join(' '),
    );
    return switch (answer) {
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
            body: HousePurposeView(
              house: HouseData.fromJson({'r_adress': 'Улица, 1', ...house}),
              style: const TextStyle(),
              noteStyle: const TextStyle(),
              accent: Colors.black,
              row: (content) => Row(
                children: [const Text('Назначение'), Expanded(child: content)],
              ),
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

  testWidgets('An AI searches for a visitor who has signed in', (tester) async {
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
        expect(find.text('ИИ ищет в интернете…'), findsOneWidget);
        for (var i = 0; i < 2; i++) {
          await tester.pump(const Duration(seconds: 3));
          await tester.pump();
        }
        await tester.pump();
        expect(find.text('Жилой дом'), findsOneWidget);
        expect(find.text('Собрано ИИ'), findsOneWidget);
        expect(find.text('citywalls.ru'), findsOneWidget);
        expect(find.byType(InkWell), findsOneWidget);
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

  testWidgets('Nothing is shown when nothing is known', (tester) async {
    for (final status in [404, 429, 502]) {
      await _show(tester, {'purpose_url': _path}, [204, status],
          signedIn: true, (_) async {
        expect(find.text('Назначение'), findsNothing, reason: '$status');
      });
    }
  });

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
