import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/ui/widgets/illustration_stats.dart';

Map<String, dynamic> _problem({String algorithm = 'beta'}) => {
  'house_id': '0123456789abcdef',
  'algorithm': algorithm,
  'edition': '1',
  'category': 'provider_auth',
  'stage': 'painting',
  'status': 'failed',
  'count': 4,
  'first_at': '2026-12-30T09:00:00Z',
  'last_at': '2026-12-30T10:00:00Z',
  'raw_response': 'SECRET_DO_NOT_DISPLAY',
};

Future<AccountCubit> _open(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({'account.session': 'owner'});
  final account = await AccountCubit.load();
  await tester.pumpWidget(
    BlocProvider.value(
      value: account,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showIllustrationNotes(context, []),
              child: const Text('Журнал'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Журнал'));
  await tester.pumpAndSettle();
  addTearDown(account.close);
  return account;
}

void main() {
  testWidgets('Owner journal filters, paginates and refreshes', (tester) async {
    final calls = <Map<String, String>>[];
    await http.runWithClient(
      () async {
        await _open(tester);
        expect(find.text('Ошибка авторизации сервиса'), findsOneWidget);
        expect(find.text('Не получилось · Повторов: 4'), findsOneWidget);
        expect(find.text('Здание: 0123456789abcdef'), findsOneWidget);
        expect(find.textContaining('SECRET_DO_NOT_DISPLAY'), findsNothing);
        await tester.tap(find.text('Все алгоритмы'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Новый (beta)').last);
        await tester.pumpAndSettle();
        expect(calls.last['algorithm'], 'beta');
        await tester.tap(find.text('Все исходы'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Не получилось').last);
        await tester.pumpAndSettle();
        expect(calls.last['status'], 'failed');
        final next = find.text('Следующая страница');
        await tester.ensureVisible(next);
        await tester.tap(next);
        await tester.pumpAndSettle();
        expect(calls.last['offset'], '50');
        await tester.ensureVisible(find.byTooltip('Обновить журнал'));
        await tester.tap(find.byTooltip('Обновить журнал'));
        await tester.pumpAndSettle();
        expect(calls.last['offset'], '0');
      },
      () => MockClient((request) async {
        expect(request.url.path, '/v1/illustrations/problems');
        expect(request.headers['Authorization'], 'Bearer owner');
        calls.add(request.url.queryParameters);
        return http.Response(
          jsonEncode({
            'problems': [_problem()],
            'total': 51,
            if (request.url.queryParameters['offset'] == '0') 'next_offset': 50,
          }),
          200,
        );
      }),
    );
  });

  for (final code in [401, 403]) {
    testWidgets('Access $code clears previously visible data', (tester) async {
      var status = 200;
      await http.runWithClient(
        () async {
          await _open(tester);
          expect(find.text('Ошибка авторизации сервиса'), findsOneWidget);
          status = code;
          await tester.tap(find.byTooltip('Обновить журнал'));
          await tester.pumpAndSettle();
          expect(find.text('Ошибка авторизации сервиса'), findsNothing);
          expect(
            find.textContaining(
              code == 401 ? 'Сессия истекла' : 'доступен только владельцу',
            ),
            findsOneWidget,
          );
        },
        () => MockClient(
          (request) async => http.Response(
            jsonEncode({
              'problems': [_problem()],
              'total': 1,
            }),
            status,
          ),
        ),
      );
    });
  }

  testWidgets('404 with no owner stats never shows legacy notes', (
    tester,
  ) async {
    await http.runWithClient(
      () async {
        await _open(tester);
        expect(find.text('Журнал недоступен.'), findsOneWidget);
        expect(find.textContaining('Старый журнал'), findsNothing);
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/problems'))
          return http.Response('{}', 404);
        return http.Response(
          jsonEncode({
            'drawn': 1,
            'failed': 0,
            'drawn_today': 0,
            'left_today': 20,
            'per_day': 20,
          }),
          200,
        );
      }),
    );
  });
  testWidgets('Signing out removes data and stops journal requests', (
    tester,
  ) async {
    var calls = 0;
    await http.runWithClient(
      () async {
        final account = await _open(tester);
        expect(find.text('Ошибка авторизации сервиса'), findsOneWidget);
        await account.signOut();
        await tester.pumpAndSettle();
        expect(find.text('Ошибка авторизации сервиса'), findsNothing);
        expect(find.text('Войдите в аккаунт владельца.'), findsOneWidget);
        expect(calls, 1);
      },
      () => MockClient((request) async {
        calls++;
        return http.Response(
          jsonEncode({
            'problems': [_problem()],
            'total': 1,
          }),
          200,
        );
      }),
    );
  });
}
