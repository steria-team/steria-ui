import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/illustration_problems.dart';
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
  test('Diagnostic metadata accepts only typed status and fixed code/operation vocabulary', () {
    final safe = IllustrationProblem.fromJson({
      ..._problem(),
      'house_id': 'samui-0123456789abcdef',
      'http_status': 400,
      'provider_code': 'invalid_image_format',
      'operation': 'paint',
      'category': 'invalid_image_input',
    });
    expect(safe.houseId, 'samui-0123456789abcdef');
    expect(safe.httpStatus, 400);
    expect(safe.providerCode, 'invalid_image_format');
    expect(safe.operation, 'Генерация изображения');
    expect(safe.category, 'Ошибка входных фотографий');
    for (final value in [
      'token_secret_abc',
      'INVALID_IMAGE_FORMAT',
      'https://private.invalid',
      'x\nraw',
    ]) {
      final unsafe = IllustrationProblem.fromJson({
        ..._problem(),
        'http_status': '200',
        'provider_code': value,
        'operation': value,
        'category': value,
      });
      expect(unsafe.httpStatus, isNull);
      expect(unsafe.providerCode, isNull);
      expect(unsafe.operation, isNull);
      expect(unsafe.category, 'Другая причина');
    }
    expect(
      IllustrationProblem.fromJson({..._problem(), 'http_status': 999})
          .httpStatus,
      isNull,
    );
    expect(IllustrationProblem.fromJson(_problem()).providerCode, isNull);
  });

  test(
    'Beta evidence categories and safe ART metadata decode without raw data',
    () {
      const categories = {
        'beta_no_photo_candidates': 'Не найдено подходящих фотографий',
        'beta_no_observations': 'На фотографиях не найдено полезных признаков',
        'beta_no_shape_candidate': 'Не найдены признаки формы здания',
        'beta_review_no_accepted_facts': 'Проверка не приняла ни одного факта',
        'beta_review_no_verified_shape': 'Проверка не подтвердила форму здания',
        'beta_review_no_full_object':
            'Проверка не подтвердила полный вид здания',
      };
      for (final item in categories.entries) {
        expect(
          IllustrationProblem.fromJson({..._problem(), 'category': item.key})
              .category,
          item.value,
        );
      }
      for (final parameter in ['prompt', 'size', 'model']) {
        final safe = IllustrationProblem.fromJson({
          ..._problem(),
          'provider_parameter': parameter,
          'prompt_runes': 130,
          'prompt_utf8_bytes': 210,
          'prompt_utf16_units': 131,
        });
        expect(safe.providerParameter, parameter);
        expect(safe.promptRunes, 130);
        expect(safe.promptUtf8Bytes, 210);
        expect(safe.promptUtf16Units, 131);
      }
      for (final value in [
        null,
        '',
        'SECRET',
        '123',
        -1,
        0,
        1.5,
        true,
        9007199254740992,
      ]) {
        final unsafe = IllustrationProblem.fromJson({
          ..._problem(),
          'provider_parameter': value,
          'prompt_runes': value,
          'prompt_utf8_bytes': value,
          'prompt_utf16_units': value,
        });
        expect(unsafe.providerParameter, isNull);
        expect(unsafe.promptRunes, isNull);
        expect(unsafe.promptUtf8Bytes, isNull);
        expect(unsafe.promptUtf16Units, isNull);
      }
      final old = IllustrationProblem.fromJson(_problem());
      expect(old.providerParameter, isNull);
      expect(old.promptRunes, isNull);
      expect(old.promptUtf8Bytes, isNull);
      expect(old.promptUtf16Units, isNull);
    },
  );

  testWidgets(
    'ART metadata remains read-only and does not imply HTTP 400 recovered',
    (tester) async {
      await http.runWithClient(
        () async {
          await _open(tester);
          expect(
            find.text('Проверка не подтвердила полный вид здания'),
            findsOneWidget,
          );
          expect(find.text('HTTP 400'), findsOneWidget);
          expect(find.text('Параметр ошибки ART: prompt'), findsOneWidget);
          expect(
            find.text(
              'Длина запроса ART: 130 символов Unicode · 210 байт UTF-8 · 131 единиц UTF-16',
            ),
            findsOneWidget,
          );
          expect(find.text('Не получилось · Повторов: 4'), findsNWidgets(2));
          expect(find.textContaining('Исправлено при генерации'), findsNothing);
          expect(find.textContaining('SECRET'), findsNothing);
          expect(find.textContaining('Параметр ошибки ART:'), findsOneWidget);
          expect(find.textContaining('Длина запроса ART:'), findsOneWidget);
        },
        () => MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.url.path, '/v1/illustrations/problems');
          expect(request.headers['Authorization'], 'Bearer owner');
          return http.Response(
            jsonEncode({
              'problems': [
                {
                  ..._problem(),
                  'http_status': 400,
                  'category': 'provider_request',
                  'provider_parameter': 'prompt',
                  'prompt_runes': 130,
                  'prompt_utf8_bytes': 210,
                  'prompt_utf16_units': 131,
                  'prompt': 'SECRET_PROMPT',
                },
                {
                  ..._problem(),
                  'category': 'beta_review_no_full_object',
                  'provider_parameter': 'SECRET_PARAMETER',
                  'prompt_runes': 'SECRET_COUNT',
                  'prompt_utf8_bytes': -5,
                  'prompt_utf16_units': 0,
                },
              ],
              'total': 2,
            }),
            200,
          );
        }),
      );
    },
  );

  testWidgets(
    'Journal displays only sanitized provider diagnostics and honest response status',
    (tester) async {
      await http.runWithClient(
        () async {
          await _open(tester);
          expect(find.text('Ошибка входных фотографий'), findsOneWidget);
          expect(find.text('Операция: Генерация изображения'), findsOneWidget);
          expect(find.text('HTTP 400'), findsOneWidget);
          expect(
            find.text('Код сервиса: invalid_image_format'),
            findsOneWidget,
          );
          expect(find.textContaining('SECRET_DO_NOT_DISPLAY'), findsNothing);
          expect(find.textContaining('SECRET_PROVIDER_TOKEN'), findsNothing);
          expect(
            find.text('Прервано при перезапуске, исход неизвестен'),
            findsOneWidget,
          );
        },
        () => MockClient(
          (r) async => http.Response(
            jsonEncode({
              'problems': [
                {
                  ..._problem(),
                  'http_status': 400,
                  'provider_code': 'invalid_image_format',
                  'operation': 'paint',
                  'category': 'invalid_image_input',
                },
                {
                  ..._problem(),
                  'http_status': 'SECRET_PROVIDER_TOKEN',
                  'provider_code': 'SECRET_PROVIDER_TOKEN',
                  'operation': 'SECRET_PROVIDER_TOKEN',
                  'category': 'interrupted_unknown',
                },
              ],
              'total': 2,
            }),
            200,
          ),
        ),
      );
    },
  );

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
