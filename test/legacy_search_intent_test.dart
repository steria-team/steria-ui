import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/architect_biography.dart';
import 'package:steriaf/ui/widgets/house_purpose.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';

const path = '/v1/purpose/ed4da3b9acde8aac';
Widget content(bool biography) => biography
    ? ArchitectBiography(
        architect: 'RMJM',
        house: 'Улица, 1',
        frame: (c) => c,
        color: Colors.black,
        secondary: Colors.black54,
        accent: Colors.blue,
      )
    : HousePurposeView(
        house: const HouseData(
          name: 'Дом',
          address: 'Улица, 1',
          purposeUrl: path,
        ),
        style: const TextStyle(),
        noteStyle: const TextStyle(),
        accent: Colors.blue,
        row: (c) => c,
      );

Future<void> mount(
  WidgetTester tester,
  AccountCubit account,
  bool biography,
) async {
  await tester.pumpWidget(
    BlocProvider.value(
      value: account,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(body: SingleChildScrollView(child: content(biography))),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final biography in [false, true]) {
    final label = biography ? 'Найти биографию' : 'Найти назначение';
    testWidgets(
      '$label: initial and reopen GET only; lost explicit launch locks POST',
      (tester) async {
        SharedPreferences.setMockInitialValues({'account.session': 'signed'});
        final account = await AccountCubit.load();
        addTearDown(account.close);
        final requests = <http.Request>[];
        await http.runWithClient(
          () async {
            await mount(tester, account, biography);
            expect(find.text(label), findsOneWidget);
            expect(requests.map((r) => r.method), ['GET']);
            await tester.pumpWidget(const SizedBox());
            await tester.pumpAndSettle();
            await mount(tester, account, biography);
            expect(find.text(label), findsOneWidget);
            expect(requests.map((r) => r.method), ['GET', 'GET']);
            await tester.tap(find.text(label));
            await tester.pumpAndSettle();
            expect(requests.map((r) => r.method), ['GET', 'GET', 'POST']);
            expect(
              find.textContaining('Не удалось подтвердить состояние'),
              findsOneWidget,
            );
            await tester.pumpWidget(const SizedBox());
            await tester.pumpAndSettle();
            await mount(tester, account, biography);
            expect(find.text(label), findsNothing);
            expect(
              find.textContaining('Повторный поиск не запускается'),
              findsOneWidget,
            );
            await tester.tap(find.text('Проверить состояние'));
            await tester.pumpAndSettle();
            expect(requests.map((r) => r.method), [
              'GET',
              'GET',
              'POST',
              'GET',
              'GET',
            ]);
            expect(
              requests
                  .where((r) => r.method == 'POST')
                  .single
                  .headers['X-Steria-Intent'],
              'explicit-search',
            );
            expect(
              requests
                  .where((r) => r.method == 'GET')
                  .every((r) => r.headers['X-Steria-Intent'] == null),
              true,
            );
            await tester.pumpWidget(const SizedBox());
          },
          () => MockClient((request) async {
            requests.add(request);
            if (request.method == 'POST')
              throw http.ClientException('connection lost after send');
            return http.Response('', 204);
          }),
        );
      },
    );
    testWidgets(
      '$label: definitive pause only allows another deliberate tap after fresh GET',
      (tester) async {
        SharedPreferences.setMockInitialValues({'account.session': 'signed'});
        final account = await AccountCubit.load();
        addTearDown(account.close);
        final calls = <http.Request>[];
        var posts = 0;
        await http.runWithClient(
          () async {
            await mount(tester, account, biography);
            expect(calls.map((r) => r.method), ['GET']);
            await tester.tap(find.text(label));
            await tester.pumpAndSettle();
            expect(
              find.textContaining('Поиск временно приостановлен'),
              findsOneWidget,
            );
            expect(find.text(label), findsNothing);
            expect(posts, 1);
            await tester.tap(find.text('Проверить состояние'));
            await tester.pumpAndSettle();
            expect(calls.map((r) => r.method), ['GET', 'POST', 'GET']);
            expect(find.text(label), findsOneWidget);
            expect(posts, 1);
            await tester.pump(const Duration(seconds: 10));
            expect(posts, 1);
            await tester.tap(find.text(label));
            await tester.pumpAndSettle();
            expect(posts, 2);
            expect(find.byType(ResearchDesk), findsOneWidget);
            expect(
              calls
                  .where((r) => r.method == 'POST')
                  .every(
                    (r) => r.headers['X-Steria-Intent'] == 'explicit-search',
                  ),
              true,
            );
            await tester.pumpWidget(const SizedBox());
          },
          () => MockClient((r) async {
            calls.add(r);
            if (r.method == 'GET') return http.Response('', 204);
            posts++;
            return posts == 1
                ? http.Response('{"reason":"night_experiment_active"}', 429)
                : http.Response('', 202);
          }),
        );
      },
    );
    testWidgets(
      '$label: a stale sibling absent view requires a fresh read after denial',
      (tester) async {
        SharedPreferences.setMockInitialValues({'account.session': 'signed'});
        final account = await AccountCubit.load();
        addTearDown(account.close);
        final calls = <http.Request>[];
        var posts = 0;
        await http.runWithClient(
          () async {
            await tester.pumpWidget(
              BlocProvider.value(
                value: account,
                child: MaterialApp(
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(disableAnimations: true),
                    child: child!,
                  ),
                  home: Scaffold(
                    body: SingleChildScrollView(
                      child: Column(
                        children: [content(biography), content(biography)],
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(find.text(label), findsNWidgets(2));
            expect(calls.map((r) => r.method), ['GET', 'GET']);
            await tester.tap(find.text(label).first);
            await tester.pumpAndSettle();
            expect(posts, 1);
            expect(
              find.textContaining('Поиск временно приостановлен'),
              findsOneWidget,
            );
            // Second view's old absent result was read before the denial. A tap
            // may now read status, but must never submit from stale availability.
            final stale = find.text(label);
            if (stale.evaluate().isNotEmpty) {
              await tester.ensureVisible(stale.last);
              await tester.tap(stale.last);
            } else {
              final check = find.text('Проверить состояние').last;
              await tester.ensureVisible(check);
              await tester.tap(check);
            }
            await tester.pumpAndSettle();
            expect(posts, 1);
            expect(calls.map((r) => r.method), ['GET', 'GET', 'POST', 'GET']);
            expect(find.text(label), findsOneWidget);
            await tester.ensureVisible(find.text(label));
            await tester.tap(find.text(label));
            await tester.pumpAndSettle();
            expect(posts, 2);
            expect(find.byType(ResearchDesk), findsOneWidget);
            await tester.pumpWidget(const SizedBox());
          },
          () => MockClient((r) async {
            calls.add(r);
            if (r.method == 'GET') return http.Response('', 204);
            posts++;
            return posts == 1
                ? http.Response('{"reason":"night_experiment_active"}', 429)
                : http.Response('', 202);
          }),
        );
      },
    );
    testWidgets(
      '$label: observed running GET then absent cannot create new job',
      (tester) async {
        SharedPreferences.setMockInitialValues({'account.session': 'signed'});
        final account = await AccountCubit.load();
        addTearDown(account.close);
        final requests = <http.Request>[];
        await http.runWithClient(
          () async {
            await mount(tester, account, biography);
            expect(find.byType(ResearchDesk), findsOneWidget);
            expect(find.text(label), findsNothing);
            await tester.pump(const Duration(seconds: 3));
            await tester.pumpAndSettle();
            expect(find.byType(ResearchDesk), findsNothing);
            expect(find.text(label), findsNothing);
            expect(requests.map((r) => r.method), ['GET', 'GET']);
            await tester.pumpWidget(const SizedBox());
            await tester.pumpAndSettle();
            await mount(tester, account, biography);
            expect(find.text(label), findsNothing);
            expect(requests.map((r) => r.method), ['GET', 'GET', 'GET']);
            await tester.pumpWidget(const SizedBox());
          },
          () => MockClient((request) async {
            requests.add(request);
            return http.Response('', requests.length == 1 ? 202 : 204);
          }),
        );
      },
    );
  }
  test('unsafe legacy purpose URL never transmits explicit authorization or intent', () async {
    final calls = <http.Request>[];
    await http.runWithClient(
      () async {
        await expectLater(
          HouseRepository().startPurpose(
            'https://untrusted.example/v1/purpose/id',
            session: 'signed',
          ),
          throwsFormatException,
        );
        expect(calls, isEmpty);
      },
      () => MockClient((r) async {
        calls.add(r);
        return http.Response('', 204);
      }),
    );
  });
}
