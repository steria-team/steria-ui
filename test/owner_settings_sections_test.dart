import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/owner_card_auto_budget.dart';
import 'package:steriaf/ui/widgets/owner_expense_settings.dart';
import 'package:steriaf/ui/widgets/owner_msk_photo_experiment.dart';
import 'package:steriaf/ui/widgets/owner_msk_photo_review.dart';
import 'package:steriaf/ui/widgets/owner_msk_smart_experiment.dart';

const _ledgerPath = '/v1/admin/ai-expenses';
const _automaticPath = '/v1/admin/card-auto-budget';
const _experimentPaths = {
  '/v1/admin/msk-photo-experiment',
  '/v1/admin/msk-photo-experiment-v2',
  '/v1/admin/msk-smart-experiment',
  '/v1/admin/msk-photo-review',
};

http.Response _json(Object data) => http.Response.bytes(
  utf8.encode(jsonEncode(data)),
  200,
  headers: {'content-type': 'application/json'},
);

http.Response _ledger(http.Request request) => _json({
  'day': request.url.queryParameters['day'],
  'currency': 'RUB',
  'coverage_started_at': '2026-12-31T00:00:00Z',
  'historical_complete': false,
  'call_count': 0,
  'reserved_milli_rub': 0,
  'estimated_milli_rub': 0,
  'actual_milli_rub': null,
  'unknown_exposure_milli_rub': 0,
  'unpriced_call_count': 0,
  'by_operation': [],
  'calls': [],
  'next_offset': null,
});

http.Response _budget() => _json({
  'enabled': true,
  'configured': true,
  'owner_enabled': true,
  'halted': false,
  'day': '2026-12-31',
  'limit_milli_rub': 200000,
  'reserved_milli_rub': 12000,
  'remaining_milli_rub': 188000,
  'unknown_exposure_milli_rub': 1000,
});

Future<AccountCubit> _mount(
  WidgetTester tester, {
  OwnerSettingsContent content = OwnerSettingsContent.all,
  bool glass = false,
  String? session = 'owner',
  bool initiallyExpandHistory = false,
  ValueNotifier<OwnerSettingsContent>? selection,
}) async {
  SharedPreferences.setMockInitialValues({
    'account.session': ?session,
    'appearance.animations': false,
  });
  final account = await AccountCubit.load();
  final appearance = await AppearanceCubit.load();
  final navigator = NavigatorBloc(
    initialDestination: SteriaDestination.settings,
  );
  addTearDown(account.close);
  addTearDown(appearance.close);
  addTearDown(navigator.close);
  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider.value(value: account),
        BlocProvider.value(value: appearance),
        BlocProvider.value(value: navigator),
      ],
      child: MaterialApp(
        theme: glass ? glassThemeData(Brightness.dark) : ThemeData(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: selection == null
                ? OwnerExpenseSettings(
                    content: content,
                    initiallyExpandHistory: initiallyExpandHistory,
                  )
                : ValueListenableBuilder<OwnerSettingsContent>(
                    valueListenable: selection,
                    builder: (_, value, __) =>
                        OwnerExpenseSettings(content: value),
                  ),
          ),
        ),
      ),
    ),
  );
  return account;
}

void _expectPanels(OwnerSettingsContent content) {
  final expenses =
      content == OwnerSettingsContent.all ||
      content == OwnerSettingsContent.expenses;
  final automatic =
      content == OwnerSettingsContent.all ||
      content == OwnerSettingsContent.automatic;
  final experiments =
      content == OwnerSettingsContent.all ||
      content == OwnerSettingsContent.experiments;
  expect(find.text('Расходы ИИ'), expenses ? findsOneWidget : findsNothing);
  expect(
    find.byType(OwnerCardAutoBudget),
    automatic ? findsOneWidget : findsNothing,
  );
  expect(
    find.byType(OwnerMskPhotoExperiment),
    experiments ? findsNWidgets(2) : findsNothing,
  );
  expect(
    find.byType(OwnerMskSmartExperiment),
    experiments ? findsOneWidget : findsNothing,
  );
  expect(
    find.byType(OwnerPhotoReviewEntry),
    experiments ? findsOneWidget : findsNothing,
  );
}

void main() {
  for (final glass in [false, true]) {
    for (final content in OwnerSettingsContent.values) {
      testWidgets(
        '$content glass=$glass mounts and reads only selected panels',
        (tester) async {
          final calls = <http.Request>[];
          await http.runWithClient(
            () async {
              final account = await _mount(
                tester,
                content: content,
                glass: glass,
              );
              await tester.pumpAndSettle();
              _expectPanels(content);
              final expected = {
                _ledgerPath,
                if (content == OwnerSettingsContent.all ||
                    content == OwnerSettingsContent.automatic)
                  _automaticPath,
                if (content == OwnerSettingsContent.all ||
                    content == OwnerSettingsContent.experiments)
                  ..._experimentPaths,
              };
              expect(calls.map((call) => call.url.path).toSet(), expected);
              expect(calls, hasLength(expected.length));
              expect(calls.every((call) => call.method == 'GET'), isTrue);
              expect(
                calls.every(
                  (call) => call.headers['authorization'] == 'Bearer owner',
                ),
                isTrue,
              );
              if (content == OwnerSettingsContent.automatic) {
                expect(
                  find.textContaining('Общий лимит сведений и рисунков'),
                  findsOneWidget,
                );
                expect(find.text('История обращений'), findsNothing);
              }
              await account.expired();
              await tester.pumpAndSettle();
              expect(find.byType(OwnerCardAutoBudget), findsNothing);
              expect(find.byType(OwnerMskPhotoExperiment), findsNothing);
              expect(find.byType(OwnerMskSmartExperiment), findsNothing);
              expect(find.byType(OwnerPhotoReviewEntry), findsNothing);
              expect(find.text('Расходы ИИ'), findsNothing);
              expect(tester.takeException(), isNull);
            },
            () => MockClient((request) async {
              calls.add(request);
              if (request.url.path == _ledgerPath) return _ledger(request);
              if (request.url.path == _automaticPath) return _budget();
              return http.Response('', 404);
            }),
          );
        },
      );
    }
  }

  for (final content in OwnerSettingsContent.values.where(
    (value) => value != OwnerSettingsContent.all,
  )) {
    for (final status in [401, 403, 404]) {
      testWidgets(
        '$content unavailable owner gate $status shows no private panel',
        (tester) async {
          final calls = <http.Request>[];
          await http.runWithClient(
            () async {
              await _mount(tester, content: content);
              await tester.pumpAndSettle();
              expect(
                find.text('Раздел сейчас недоступен для этого аккаунта.'),
                findsOneWidget,
              );
              expect(find.text('Проверить доступ'), findsOneWidget);
              expect(find.byType(OwnerCardAutoBudget), findsNothing);
              expect(find.byType(OwnerMskPhotoExperiment), findsNothing);
              expect(calls.map((call) => call.url.path), [_ledgerPath]);
              expect(calls.single.method, 'GET');
            },
            () => MockClient((request) async {
              calls.add(request);
              return http.Response('', status);
            }),
          );
        },
      );
    }
  }

  testWidgets('guest standalone section is explicit and sends no requests', (
    tester,
  ) async {
    final calls = <http.Request>[];
    await http.runWithClient(
      () async {
        await _mount(
          tester,
          content: OwnerSettingsContent.expenses,
          session: null,
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Раздел сейчас недоступен для этого аккаунта.'),
          findsOneWidget,
        );
        expect(find.text('Проверить доступ'), findsNothing);
        expect(calls, isEmpty);
      },
      () => MockClient((request) async {
        calls.add(request);
        return http.Response('', 404);
      }),
    );
  });

  testWidgets('default all keeps unavailable sections hidden', (tester) async {
    expect(const OwnerExpenseSettings().content, OwnerSettingsContent.all);
    await http.runWithClient(() async {
      await _mount(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('owner-expense-summary')), findsNothing);
      expect(
        find.byKey(const ValueKey('owner-settings-unavailable')),
        findsNothing,
      );
    }, () => MockClient((_) async => http.Response('', 403)));
  });

  testWidgets('missing tool capabilities have neutral standalone fallbacks', (
    tester,
  ) async {
    final selection = ValueNotifier(OwnerSettingsContent.automatic);
    addTearDown(selection.dispose);
    await http.runWithClient(
      () async {
        await _mount(tester, selection: selection);
        await tester.pumpAndSettle();
        expect(
          find.text('Автоматическое дополнение сейчас недоступно.'),
          findsOneWidget,
        );
        selection.value = OwnerSettingsContent.experiments;
        await tester.pumpAndSettle();
        expect(
          find.text('Первый этап поиска фото сейчас недоступен.'),
          findsOneWidget,
        );
        expect(
          find.text('Второй этап поиска фото сейчас недоступен.'),
          findsOneWidget,
        );
        expect(find.text('SMART-поиск сейчас недоступен.'), findsOneWidget);
        expect(
          find.text('Проверка фотографий сейчас недоступна.'),
          findsOneWidget,
        );
        expect(find.byType(OwnerCardAutoBudget), findsNothing);
      },
      () => MockClient((request) async {
        if (request.url.path == _ledgerPath) return _ledger(request);
        return http.Response('', 404);
      }),
    );
  });

  testWidgets(
    'changing section mounts the new tools without another owner read',
    (tester) async {
      final selection = ValueNotifier(OwnerSettingsContent.expenses);
      addTearDown(selection.dispose);
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await _mount(tester, selection: selection);
          await tester.pumpAndSettle();
          _expectPanels(selection.value);
          expect(calls, hasLength(1));
          selection.value = OwnerSettingsContent.automatic;
          await tester.pumpAndSettle();
          _expectPanels(selection.value);
          expect(calls.map((call) => call.url.path), [
            _ledgerPath,
            _automaticPath,
          ]);
          selection.value = OwnerSettingsContent.experiments;
          await tester.pumpAndSettle();
          _expectPanels(selection.value);
          expect(
            calls.where((call) => call.url.path == _ledgerPath),
            hasLength(1),
          );
          expect(
            calls.skip(2).map((call) => call.url.path).toSet(),
            _experimentPaths,
          );
          expect(calls.every((call) => call.method == 'GET'), isTrue);
          expect(tester.takeException(), isNull);
        },
        () => MockClient((request) async {
          calls.add(request);
          if (request.url.path == _ledgerPath) return _ledger(request);
          if (request.url.path == _automaticPath) return _budget();
          return http.Response('', 404);
        }),
      );
    },
  );

  testWidgets('history entry opens its existing journal expanded', (
    tester,
  ) async {
    await http.runWithClient(() async {
      await _mount(
        tester,
        content: OwnerSettingsContent.expenses,
        initiallyExpandHistory: true,
      );
      await tester.pumpAndSettle();
      expect(find.text('За этот период записей нет.'), findsOneWidget);
      expect(find.byType(OwnerCardAutoBudget), findsNothing);
      expect(
        tester
            .widget<ExpansionTile>(
              find.byKey(const PageStorageKey('owner-expense-history')),
            )
            .initiallyExpanded,
        isTrue,
      );
    }, () => MockClient((request) async => _ledger(request)));
  });

  testWidgets('late owner response after sign-out cannot mount a tool', (
    tester,
  ) async {
    final response = Completer<http.Response>();
    final calls = <http.Request>[];
    await http.runWithClient(
      () async {
        final account = await _mount(
          tester,
          content: OwnerSettingsContent.experiments,
        );
        await tester.pump();
        expect(calls, hasLength(1));
        await account.signOut();
        await tester.pump();
        response.complete(_ledger(calls.single));
        await tester.pumpAndSettle();
        expect(find.byType(OwnerMskPhotoExperiment), findsNothing);
        expect(find.byType(OwnerMskSmartExperiment), findsNothing);
        expect(find.byType(OwnerPhotoReviewEntry), findsNothing);
        expect(calls, hasLength(1));
        expect(tester.takeException(), isNull);
      },
      () => MockClient((request) {
        calls.add(request);
        return response.future;
      }),
    );
  });

  testWidgets(
    'outage fallback does not mount tools; retry reads selected section',
    (tester) async {
      var outage = true;
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await _mount(tester, content: OwnerSettingsContent.automatic);
          await tester.pumpAndSettle();
          expect(
            find.text('Раздел временно недоступен. Попробуйте обновить.'),
            findsOneWidget,
          );
          expect(find.byType(OwnerCardAutoBudget), findsNothing);
          expect(
            calls.where((call) => call.url.path == _automaticPath),
            isEmpty,
          );
          outage = false;
          await tester.tap(find.text('Проверить доступ'));
          await tester.pumpAndSettle();
          expect(find.byType(OwnerCardAutoBudget), findsOneWidget);
          expect(
            find.text('Раздел временно недоступен. Попробуйте обновить.'),
            findsNothing,
          );
          expect(
            calls.where((call) => call.url.path == _automaticPath),
            hasLength(1),
          );
          expect(calls.every((call) => call.method == 'GET'), isTrue);
          expect(tester.takeException(), isNull);
        },
        () => MockClient((request) async {
          calls.add(request);
          if (request.url.path == _ledgerPath)
            return outage ? http.Response('', 503) : _ledger(request);
          if (request.url.path == '/v1/illustrations/stats') {
            return _json({
              'drawn': 1,
              'failed': 0,
              'drawn_today': 1,
              'left_today': 5,
              'per_day': 6,
              'owner': {'spent_usd': 1.0, 'since': '2026-12-30', 'notes': []},
            });
          }
          if (request.url.path == _automaticPath) return _budget();
          return http.Response('', 404);
        }),
      );
    },
  );
}
