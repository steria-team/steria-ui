import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/ui/widgets/owner_card_auto_budget.dart';

void main() {
  for (final authorized in [true, false]) {
    testWidgets('automatic owner cap is authenticated read-only ($authorized)', (tester) async {
      SharedPreferences.setMockInitialValues({'account.session': 'fixture'});
      final calls = <http.Request>[];
      await http.runWithClient(() async {
        final account = await AccountCubit.load();
        addTearDown(account.close);
        await tester.pumpWidget(BlocProvider.value(
          value: account,
          child: const MaterialApp(home: Scaffold(body: OwnerCardAutoBudget(session: 'fixture'))),
        ));
        await tester.pumpAndSettle();
        expect(calls, hasLength(1));
        expect(calls.single.method, 'GET');
        expect(calls.single.headers['authorization'], 'Bearer fixture');
        if (authorized) {
          expect(find.text('Включено только для владельца'), findsOneWidget);
          expect(find.textContaining('Общий лимит сведений и рисунков:'), findsOneWidget);
          expect(find.textContaining('Резерв не является фактическим списанием'), findsOneWidget);
          await account.expired();
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('owner-card-auto-budget')), findsNothing);
        } else {
          expect(find.byKey(const ValueKey('owner-card-auto-budget')), findsNothing);
        }
        expect(calls.where((r) => r.url.path == '/v1/admin/card-auto-budget'), hasLength(1));
        expect(calls.every((r)=>r.method=='GET'), isTrue);
      }, () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == '/v1/auth') return http.Response('{"providers":["yandex"]}',200);
        expect(r.url.path, '/v1/admin/card-auto-budget');
        if (!authorized) return http.Response('', 403);
        return http.Response(jsonEncode({
          'enabled': true, 'configured': true, 'owner_enabled': true, 'halted': false, 'day': '2026-12-31', 'limit_milli_rub': 200000,
          'reserved_milli_rub': 12000, 'remaining_milli_rub': 188000,
          'unknown_exposure_milli_rub': 1000,
        }), 200);
      }));
    });
  }
  testWidgets('owner toggle only writes explicit settings after confirmation; unknown uses GET', (tester) async {
    SharedPreferences.setMockInitialValues({'account.session': 'fixture'});
    final writes = <http.Request>[];
    final saving = Completer<http.Response>();
    final state = {
      'configured': true, 'owner_enabled': false, 'enabled': false, 'halted': false,
      'day': '2026-12-31', 'limit_milli_rub': 200000, 'reserved_milli_rub': 0,
      'remaining_milli_rub': 200000, 'unknown_exposure_milli_rub': 0,
    };
    await http.runWithClient(() async {
      final account = await AccountCubit.load();
      addTearDown(account.close);
      await tester.pumpWidget(BlocProvider.value(value: account,
        child: const MaterialApp(home: Scaffold(body: OwnerCardAutoBudget(session: 'fixture')))));
      await tester.pumpAndSettle();
      final toggle = find.byKey(const ValueKey('owner-card-auto-setting'));
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Включить'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(writes, hasLength(1));
      expect(find.text('Сохраняю настройку…'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle).onChanged, isNull);
      saving.completeError(http.ClientException('unknown mocked save'));
      await tester.pumpAndSettle();
      expect(writes, hasLength(1));
      expect(find.textContaining('Сохранение не подтверждено'), findsOneWidget);
      expect(toggle, findsNothing);
      await tester.tap(find.byTooltip('Обновить лимит автоматических задач'));
      await tester.pumpAndSettle();
      expect(toggle, findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      expect(writes, hasLength(1));
    }, () => MockClient((r) async {
      if (r.method == 'POST') {
        writes.add(r);
        expect(r.url.path, '/v1/admin/card-auto-budget/settings');
        expect(r.headers['x-steria-intent'], 'explicit-setting');
        expect(jsonDecode(r.body), {'enabled': true, 'confirm': true});
        state['owner_enabled'] = true;
        state['enabled'] = true;
        return saving.future;
      }
      expect(r.url.path, '/v1/admin/card-auto-budget');
      return http.Response(jsonEncode(state), 200);
    }));
  });

}
