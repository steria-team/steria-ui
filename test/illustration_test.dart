import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'package:steriaf/ui/widgets/steria_motion.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart' show BuiltInMapCachingProvider;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/api/owner_http.dart' show OwnerAccessTransport;
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/construction_site.dart';
import 'package:steriaf/ui/account/sign_in_prompt.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/house_picture_switch.dart';
import 'package:steriaf/ui/widgets/building_sheet_navigation.dart';
import 'package:steriaf/ui/widgets/house_image.dart';
import 'package:steriaf/ui/widgets/reset_illustrations.dart';

import 'launch.dart';
import 'building_detail_navigation.dart';
import 'draw_building.dart';

/// A PNG of one pixel.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

const _label = 'Создано ИИ · примерный вид';

const _photo = {
  'url': '/v1/photo/1',
  'page': 'https://commons.wikimedia.org/wiki/File:A.jpg',
  'author': 'Автор',
  'license': 'CC BY-SA 4.0',
};

HouseData _house({bool photo = false}) => HouseData.fromJson({
  'r_name': 'Дом',
  'r_adress': 'Улица, дом 1',
  'illustration': '/v1/illustration/0a1b?v=2',
  if (photo) 'photo': _photo,
});

/// One answer of the backend: a status, or a stage of a drawing in progress.
/// Null means no connection.
typedef _Answer = Object?;

/// Shows a house with a backend that gives the [answers] one after another and
/// repeats the last.
Future<void> _show(
  WidgetTester tester,
  List<_Answer> answers,
  Future<void> Function(List<String> requests) body, {
  bool photo = false,
  AccountCubit? account,
}) {
  final requests = <String>[];
  final client = MockClient((request) async {
    if (request.url.path.endsWith('/story')) {
      return http.Response.bytes(
        utf8.encode(
          json.encode({
            'prompt': 'Дом с башней',
            'unique': 'Башня на углу',
            'photos': 3,
          }),
        ),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (request.url.path == '/v1/auth') {
      return http.Response('{"providers":["yandex"]}', 200);
    }
    sessions.add(request.headers['Authorization']);
    expect(
      request.headers['X-Steria-Intent'],
      request.method == 'POST' ? 'explicit-search' : null,
    );
    final answer = answers[requests.length.clamp(0, answers.length - 1)];
    requests.add('${request.method} ${request.url.path}');
    return switch (answer) {
      final String stage => http.Response(
        json.encode({'status': 'drawing', 'stage': stage}),
        202,
      ),
      200 => http.Response.bytes(_png, 200),
      -429 => http.Response('{"limit":"visitor"}', 429),
      -430 => http.Response('{"reason":"night_experiment_active"}', 429),
      final int status => http.Response('', status),
      _ => throw http.ClientException('offline'),
    };
  });
  return http.runWithClient(() async {
    await tester.pumpWidget(
      BlocProvider(
        create: (_) => account ?? AccountCubit(),
        child: MaterialApp(
          home: Scaffold(
            body: HousePicture(house: _house(photo: photo), height: 260),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await body(requests);
  }, () => client);
}

/// The headers that tell the backend who asks.
final sessions = <String?>[];

const _get = 'GET /v1/illustration/0a1b';
const _post = 'POST /v1/illustration/0a1b';

Future<void> _create(WidgetTester tester) async {
  await tester.pumpAndSettle();
  if (drawBuilding.evaluate().isNotEmpty) {
    await pickDrawing(tester, 'classic');
    await tester.pump(const Duration(milliseconds: 1));
    return;
  }
  final button = find.byKey(const ValueKey('explicit-drawing-start'));
  expect(button, findsOneWidget);
  if (button.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
  }
  await tester.tap(button);
  await tester.pump();
  await tester.pump();
}

void main() {
  for(final status in [200,202,404]){
    testWidgets('guest stored illustration status=$status never offers create/story/poll',(tester)async{
      final account=AccountCubit();
      final policy=OwnerAccessTransport(origin:Uri.parse(HouseRepository.baseUrl),currentSession:()=>'guest-test',onDenied:(){});
      OwnerAccessTransport.active=policy;expect(policy.confirmGuest('guest-test'),isTrue);
      final requests=<http.Request>[];
      addTearDown(()async{policy.revoke();OwnerAccessTransport.active=null;await account.close();});
      await http.runWithClient(()async{
        await tester.pumpWidget(BlocProvider.value(value:account,child:MaterialApp(home:Scaffold(body:
          HousePicture(house:const HouseData(name:'Fixture',address:'Exact',
            legacyId:'46c21a0ced64be76',illustration:'/v1/illustration/46c21a0ced64be76'),
            height:260,allowApproximate:false)))));
        await tester.pump();await tester.pump(const Duration(milliseconds:400));
        if(status==200){
          await tester.runAsync(()async{await precacheImage(MemoryImage(_png),tester.element(find.byType(HousePicture)));});
          await tester.pumpAndSettle();
          expect(find.text(_label),findsOneWidget);
        }else{
          await tester.pumpAndSettle();
          expect(find.text('Рисунка пока нет'),findsOneWidget);
        }
        await tester.pump(const Duration(seconds:15));await tester.pumpAndSettle();
        expect(find.text('Создать рисунок'),findsNothing);
        expect(find.text('Промпт'),findsNothing);
        expect(find.text('Проверить состояние'),findsNothing);
        expect(requests,hasLength(1));
        expect(requests.single.method,'GET');
        expect(requests.single.headers['Authorization'],'Bearer guest-test');
        await tester.pumpWidget(const SizedBox.shrink());await tester.pumpAndSettle();
      },()=>MockClient((r)async{
        requests.add(r);
        return status==200?http.Response.bytes(_png,200):http.Response(status==202?'{"stage":"queued"}':'',status);
      }));
    });
  }

  setUp(sessions.clear);

  testWidgets(
    'Long-running drawing remains active past ten minutes and retries by GET only',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final answers = <_Answer>[
        for (var i = 0; i < 400; i++) 'painting',
        204,
        200,
      ];
      await _show(tester, answers, (requests) async {
        // Old 200-poll deadline used to falsely report failure.
        for (var i = 0; i < 210; i++) {
          await tester.pump(const Duration(seconds: 3));
          await tester.pump();
        }
        expect(find.text('Рисунок не получился'), findsNothing);
        expect(find.text('Рисунок ещё готовится'), findsNothing);
        for (var i = 210; i < 405; i++) {
          await tester.pump(const Duration(seconds: 3));
          await tester.pump();
        }
        expect(find.text('Рисунок ещё готовится'), findsOneWidget);
        expect(requests.length, 400);
        await tester.tap(find.text('Проверить состояние'));
        await tester.pumpAndSettle();
        expect(find.text('Рисунок пока недоступен'), findsOneWidget);
        await tester.tap(find.text('Проверить состояние'));
        await tester.pumpAndSettle();
        expect(find.text(_label), findsOneWidget);
        expect(requests.every((r) => r == _get), isTrue);
      });
    },
  );

  testWidgets(
    'A lost start response is uncertain and checks without submitting again',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await _show(tester, [204, null, 'painting', 200], (requests) async {
        await tester.pumpAndSettle();
        expect(requests, [_get]);
        await _create(tester);
        await tester.pumpAndSettle();
        expect(find.text('Рисунок пока недоступен'), findsOneWidget);
        expect(find.text('Рисунок не получился'), findsNothing);
        expect(requests, [_get, _post]);
        await tester.tap(find.text('Проверить состояние'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(find.text(_label), findsOneWidget);
        expect(requests, [_get, _post, _get, _get]);
      });
    },
  );

  testWidgets('Photo and full drawing preview share a stable height', (
    tester,
  ) async {
    await _show(tester, [200], photo: true, (requests) async {
      final size = tester.getSize(find.byType(HousePicture));
      expect(size.height, 260);
      await tester.tap(find.text('ИИ'));
      await tester.pumpAndSettle();
      final whole = tester.getSize(find.byType(HousePicture)).height;
      expect(whole, size.height);
      final picture = tester.widget<Image>(
        find.descendant(
          of: find.byType(HousePicture),
          matching: find.byWidgetPredicate(
            (widget) => widget is Image && widget.image is MemoryImage,
          ),
        ),
      );
      expect(picture.fit, BoxFit.contain);
      await tester.tap(find.text('Фото'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(HousePicture)).height, 260);
    });
  });

  testWidgets('Offers to sign in when the backend wants it', (tester) async {
    SharedPreferences.setMockInitialValues({'account.session': 'old'});
    final left = <Uri>[];
    final account = AccountCubit(
      prefs: await SharedPreferences.getInstance(),
      leave: left.add,
    );
    await _show(tester, [204, 401], (requests) async {
      await tester.pumpAndSettle();
      expect(requests, [_get]);
      await _create(tester);
      await tester.pumpAndSettle();
      expect(requests, [_get, _post]);
      expect(sessions, [null, 'Bearer old']);
      // The session has ended.
      expect(account.state.signedIn, false);
      await tester.tap(find.text('Войти через Яндекс'));
      await tester.pump();
      expect(left.single.path, '/v1/auth/start');
    }, account: account);
  });

  testWidgets('Tells the limit of the visitor from the limit of all', (
    tester,
  ) async {
    await _show(tester, [204, -429], (requests) async {
      expect(requests, [_get]);
      await _create(tester);
      await tester.pumpAndSettle();
      expect(find.text('Ваши рисунки на сегодня закончились'), findsOneWidget);
    });
  });

  testWidgets('Starts a drawing, tells the stages and shows the prompt', (
    tester,
  ) async {
    // Losing the network while waiting is not the end.
    await _show(tester, [204, 'queued', 'searching', null, 'painting', 200], (
      requests,
    ) async {
      expect(requests, [_get]);
      await _create(tester);
      expect(requests, [_get, _post]);
      Future<void> next(String text) async {
        await tester.pump(const Duration(seconds: 3));
        await tester.pump(const Duration(milliseconds: 10));
        expect(find.text(text), findsOneWidget);
      }

      expect(find.text('Готовлю стройплощадку'), findsOneWidget);
      await next('Ищу фотографии здания');
      await next('Ищу фотографии здания');
      await next('Рисую здание');
      expect(find.text(_label), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text(_label), findsOneWidget);
      expect(find.byType(ConstructionSite), findsNothing);

      final promptTarget = find.ancestor(of: find.text('Промпт'), matching: find.byType(SteriaPressable));
      expect(tester.getSize(promptTarget).height, greaterThanOrEqualTo(44));
      expect(tester.getSize(promptTarget).width, greaterThanOrEqualTo(44));
      await tester.tap(find.text('Промпт'));
      await tester.pumpAndSettle();
      expect(find.text('Дом с башней'), findsOneWidget);
      expect(find.text('Башня на углу'), findsOneWidget);
      expect(find.textContaining('изучал здание: 3'), findsOneWidget);
      await tester.pump(const Duration(minutes: 1));
      expect(requests, [_get, _post, _get, _get, _get, _get]);
    });
  });

  for (final (answers, text) in [
    ([404], 'Рисунка пока нет'),
    ([204, 429], 'Новые рисунки появятся завтра'),
    ([502], 'Рисунок не получился'),
    ([null], 'Рисунок не получился'),
    ([204, null], 'Рисунок пока недоступен'),
  ]) {
    testWidgets('Says why there is no drawing: $answers', (tester) async {
      await _show(tester, answers, (requests) async {
        await tester.pumpAndSettle();
        if (answers.first == 204) {
          expect(requests, [_get]);
          await _create(tester);
          await tester.pumpAndSettle();
        }
        expect(find.text(text), findsOneWidget);
        expect(find.text(_label), findsNothing);
        await tester.pump(const Duration(minutes: 1));
        expect(requests, hasLength(answers.length));
      });
    });
  }

  for (final (status, message) in [
    (428, 'Сервер не подтвердил явный запуск. Проверьте состояние.'),
    (
      -430,
      'Обычная генерация временно приостановлена. Проверьте состояние позже.',
    ),
    (-429, 'Ваши рисунки на сегодня закончились'),
  ]) {
    testWidgets(
      'A rejected explicit drawing ($status) needs fresh GET and a second deliberate tap',
      (tester) async {
        await _show(tester, [204, status, 204, status], (requests) async {
          await tester.pumpAndSettle();
          expect(requests, [_get]);
          await _create(tester);
          await tester.pumpAndSettle();
          expect(find.text(message), findsOneWidget);
          expect(requests, [_get, _post]);
          expect(
            find.byKey(const ValueKey('explicit-drawing-start')),
            findsNothing,
          );
          await tester.tap(find.text('Проверить состояние'));
          await tester.pumpAndSettle();
          expect(requests, [_get, _post, _get]);
          expect(
            find.byKey(const ValueKey('explicit-drawing-start')),
            findsOneWidget,
          );
          await tester.pump(const Duration(seconds: 20));
          expect(requests, [_get, _post, _get]);
          await _create(tester);
          await tester.pumpAndSettle();
          expect(requests, [_get, _post, _get, _post]);
          expect(find.text(message), findsOneWidget);
        });
      },
    );
  }

  for (final glass in [false, true]) {
    testWidgets(
      'No-photo ${glass ? "glass" : "classic"} pair: no auto write on open, switch or history; one lost start across remount',
      (tester) async {
        SharedPreferences.setMockInitialValues({'account.session': 'signed'});
        final account = await AccountCubit.load();
        addTearDown(account.close);
        final calls = <http.Request>[];
        final pending = Completer<http.Response>();
        var ready = false;
        final house = HouseData.fromJson({
          'r_name': 'Дом без фото',
          'r_adress': 'Адрес, 1',
          'illustration': '/v1/illustration/0a1b?v=2',
          'illustration_beta': '/v1/illustration/0a1b/beta?v=1',
        });
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        tester.view.physicalSize = Size(glass ? 320 : 390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = glass ? 2 : 1;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        Future<void> mount({bool history = false}) async {
          await tester.pumpWidget(
            MultiBlocProvider(
              providers: [
                BlocProvider.value(value: account),
                BlocProvider(create: (_) => AppearanceCubit()),
              ],
              child: MaterialApp(
                theme: glass
                    ? glassThemeData(Brightness.dark)
                    : ThemeData.light(),
                home: Scaffold(
                  body: HousePicture(
                    house: house,
                    drawingFirst: history,
                    height: 260,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        int writes() => calls.where((r) => r.method == 'POST').length;
        await http.runWithClient(
          () async {
            await mount();
            expect(writes(), 0);
            // Both are read to show what has been drawn, nothing is started.
            expect(calls.map((r) => r.url.path), [
              '/v1/illustration/0a1b',
              '/v1/illustration/0a1b/beta',
            ]);
            await tester.tap(drawBuilding);
            await tester.pumpAndSettle();
            expect(find.byKey(const ValueKey('draw-classic')), findsOneWidget);
            Navigator.of(
              tester.element(find.byKey(const ValueKey('draw-classic'))),
            ).pop();
            await tester.pumpAndSettle();
            expect(writes(), 0);
            await pickDrawing(tester, 'beta');
            await tester.pump();
            expect(writes(), 1);
            expect(calls.last.url.path, '/v1/illustration/0a1b/beta');
            // The pair has been asked for: the other one is only read.
            await pickDrawing(tester, 'classic');
            await tester.pumpAndSettle();
            expect(writes(), 1);
            expect(
              find.byKey(const ValueKey('explicit-drawing-start')),
              findsNothing,
            );
            await tester.tap(find.text('Проверить состояние').hitTestable());
            await tester.pumpAndSettle();
            expect(writes(), 1);
            await tester.pumpWidget(const SizedBox());
            await tester.pump();
            await mount(history: true);
            expect(writes(), 1);
            expect(
              find.byKey(const ValueKey('explicit-drawing-start')),
              findsNothing,
            );
            pending.completeError(http.ClientException('unknown submission'));
            await tester.pumpAndSettle();
            ready = true;
            await tester.tap(find.text('Проверить состояние').hitTestable());
            await tester.pumpAndSettle();
            expect(find.text(_label), findsOneWidget);
            expect(writes(), 1);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((request) async {
            calls.add(request);
            if (request.method == 'POST') {
              expect(request.headers['Authorization'], 'Bearer signed');
              expect(request.headers['X-Steria-Intent'], 'explicit-search');
              return pending.future;
            }
            expect(request.headers['X-Steria-Intent'], isNull);
            return ready
                ? http.Response.bytes(_png, 200)
                : http.Response('', 204);
          }),
        );
      },
    );
  }

  testWidgets(
    'A definitive denial cannot clear a pair that its sibling has observed running',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final pending = Completer<http.Response>();
      final calls = <http.Request>[];
      final house = HouseData.fromJson({
        'r_name': 'Дом',
        'r_adress': 'Улица, дом 1',
        'illustration': '/v1/illustration/0a1b?v=2',
        'illustration_beta': '/v1/illustration/0a1b/beta?v=1',
      });
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            BlocProvider(
              create: (_) => AccountCubit(),
              child: MaterialApp(
                home: Scaffold(body: HousePicture(house: house, height: 300)),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await _create(tester);
          expect(calls.where((r) => r.method == 'POST'), hasLength(1));
          await pickDrawing(tester, 'beta');
          await tester.pumpAndSettle();
          expect(find.byType(ConstructionSite).hitTestable(), findsOneWidget);
          pending.complete(
            http.Response('{"reason":"night_experiment_active"}', 429),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('ИИ'));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('explicit-drawing-start')),
            findsNothing,
          );
          await tester.tap(find.text('Проверить состояние').hitTestable());
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('explicit-drawing-start')),
            findsNothing,
          );
          expect(calls.where((r) => r.method == 'POST'), hasLength(1));
          expect(
            calls.where(
              (r) => r.method == 'GET' && r.url.path.endsWith('/beta'),
            ),
            isNotEmpty,
          );
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.method == 'POST') return pending.future;
          if (r.url.path.endsWith('/beta') &&
              calls.any((call) => call.method == 'POST')) {
            return http.Response(
              '{"status":"drawing","stage":"painting"}',
              202,
            );
          }
          return http.Response('', 204);
        }),
      );
    },
  );

  testWidgets(
    'A sibling stale 204 after denial must read again before a new deliberate start',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final calls = <http.Request>[];
      final refreshedClassic = Completer<http.Response>();
      var classicReads = 0;
      final house = HouseData.fromJson({
        'r_name': 'Дом',
        'r_adress': 'Улица, дом 1',
        'illustration': '/v1/illustration/0a1b?v=2',
        'illustration_beta': '/v1/illustration/0a1b/beta?v=1',
      });
      int writes() => calls.where((r) => r.method == 'POST').length;
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            BlocProvider(
              create: (_) => AccountCubit(),
              child: MaterialApp(
                home: Scaffold(body: HousePicture(house: house, height: 300)),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(classicReads, 1);
          await pickDrawing(tester, 'beta');
          await tester.pumpAndSettle();
          expect(writes(), 1);
          await pickDrawing(tester, 'classic');
          await tester.pumpAndSettle();
          expect(classicReads, 2);
          expect(writes(), 1);
          expect(
            find.byKey(const ValueKey('explicit-drawing-start')),
            findsNothing,
          );
          refreshedClassic.complete(http.Response('', 204));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('explicit-drawing-start')),
            findsOneWidget,
          );
          expect(writes(), 1);
          await tester.pump(const Duration(seconds: 3));
          expect(writes(), 1);
          await _create(tester);
          await tester.pumpAndSettle();
          expect(writes(), 2);
          expect(
            calls.where((r) => r.method == 'POST').map((r) => r.url.path),
            ['/v1/illustration/0a1b/beta', '/v1/illustration/0a1b'],
          );
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.method == 'POST') {
            expect(r.headers['X-Steria-Intent'], 'explicit-search');
            return http.Response('{"reason":"night_experiment_active"}', 429);
          }
          if (r.url.path == '/v1/illustration/0a1b' && ++classicReads == 2) {
            return refreshedClassic.future;
          }
          return http.Response('', 204);
        }),
      );
    },
  );

  test(
    'Non-drawing or external URL cannot receive a paid intent or bearer',
    () async {
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          for (final path in [
            'https://not-authorized.example/v1/illustration/0a1b',
            '//not-authorized.example/v1/illustration/0a1b',
            '/v1/feature/other/research',
            '/v1/illustration/0a1b/story',
            '/v1/illustration/0a1b?v=1&v=2',
          ]) {
            final answer = await HouseRepository().startIllustration(
              path,
              session: 'signed',
            );
            expect(answer.status, IllustrationStatus.failed);
          }
          expect(calls, isEmpty);
        },
        () => MockClient((r) async {
          calls.add(r);
          return http.Response('', 204);
        }),
      );
    },
  );

  testWidgets(
    'City guest create opens sign-in only; restored signed card still requires a fresh explicit click',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final calls = <http.Request>[];
      final house = HouseData(
        cityId: 'msk',
        featureId: 'msk-osm-way-123',
        name: 'Фото здания',
        address: 'Адрес, 1',
        photo: featuredHouses.first.photo,
        illustration: '/v1/illustration/msk-123?v=2',
        illustrationBeta: '/v1/illustration/msk-123/beta?v=1',
      );
      Future<void> mount({required bool signed}) async {
        SharedPreferences.setMockInitialValues({
          if (signed) 'account.session': 'new-session',
        });
        final account = await AccountCubit.load();
        addTearDown(account.close);
        await tester.pumpWidget(
          BlocProvider.value(
            value: account,
            child: MaterialApp(
              home: Scaffold(body: HousePicture(house: house, height: 300)),
            ),
          ),
        );
        // Bundled photos are precached by the real app's launch helper.
        // The standalone guest fixture must decode its asset explicitly.
        final context = tester.element(find.byType(HousePicture));
        await tester.runAsync(
          () => precacheImage(houseImage(house.photo!), context),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('ИИ Бета'));
        await tester.pumpAndSettle();
      }

      await http.runWithClient(
        () async {
          await mount(signed: false);
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
          await _create(tester);
          await tester.pumpAndSettle();
          expect(find.byType(SignInPrompt), findsOneWidget);
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
          await tester.pumpWidget(const SizedBox());
          await tester.pump();
          await mount(signed: true);
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
          await _create(tester);
          await tester.pumpAndSettle();
          final write = calls.where((r) => r.method == 'POST').single;
          expect(write.headers['Authorization'], 'Bearer new-session');
          expect(write.headers['X-Steria-Intent'], 'explicit-search');
          expect(write.url.path, '/v1/illustration/msk-123/beta');
          expect(find.text('Создано ИИ Бета · примерный вид'), findsOneWidget);
        },
        () => MockClient((r) async {
          calls.add(r);
          return r.method == 'POST'
              ? http.Response.bytes(_png, 200)
              : http.Response('', 204);
        }),
      );
    },
  );

  testWidgets('Closing the page stops the questions', (tester) async {
    await _show(tester, ['queued'], (requests) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
      expect(requests, hasLength(1));
    });
  });

  testWidgets('A house with a photo is drawn once and only when asked', (
    tester,
  ) async {
    await _show(tester, [204, 'queued', 200], photo: true, (requests) async {
      await tester.pump(const Duration(minutes: 1));
      expect(requests, isEmpty);
      await tester.tap(find.text('ИИ'));
      await tester.pump();
      await tester.pump();
      expect(requests, [_get]);
      await _create(tester);
      expect(requests, [_get, _post]);
      // Going back to the photo does not stop the work.
      await tester.tap(find.text('Фото'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text(_label), findsNothing);
      await tester.tap(find.text('ИИ'));
      await tester.pumpAndSettle();
      expect(find.text(_label), findsOneWidget);
      expect(requests, [_get, _post, _get]);
    });
  });

  for (final design in ['glass', 'classic']) {
    testWidgets('$design: classic and beta stay independent while switching', (
      tester,
    ) async {
      BuiltInMapCachingProvider.getOrCreateInstance(
        cacheDirectory: '.dart_tool/illustration_page_tiles', readOnly: true,
      );
      SharedPreferences.setMockInitialValues({'appearance.design': design});
      const old = '/v1/illustration/46c21a0ced64be76';
      const beta = '$old/beta';
      final calls = <String>[];
      var started = false;
      var ready = false;
      final client = MockClient((request) async {
        final path = request.url.path;
        if (path == '/v1/house') {
          return http.Response.bytes(
            utf8.encode(
              json.encode({
                'r_name': 'Исаакиевский собор',
                'r_adress': 'Исаакиевская площадь, 4',
                'illustration': '$old?v=2',
                'illustration_beta': '$beta?v=beta1',
              }),
            ),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path == '$old/story' || path == '$beta/story') {
          calls.add('${request.method} $path');
          return http.Response.bytes(
            utf8.encode(
              json.encode({
                'prompt': path == '$beta/story'
                    ? 'Новый промпт'
                    : 'Старый промпт',
                'unique': 'Особенность',
                'photos': 1,
              }),
            ),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path == old || path == beta) {
          calls.add('${request.method} $path');
          if (request.method == 'POST') {
            expect(request.headers['X-Steria-Intent'], 'explicit-search');
            started = true;
          } else {
            expect(request.headers['X-Steria-Intent'], isNull);
          }
          if (!started) return http.Response('', 204);
          if (ready) return http.Response.bytes(_png, 200);
          return http.Response('{"status":"drawing","stage":"painting"}', 202);
        }
        return http.Response('', 404);
      });
      await http.runWithClient(() async {
        await launch(tester, width: design == 'glass' ? 390 : 600);
        await tester.tap(find.text('Исаакиевский собор'));
        await tester.pumpAndSettle();
        expect(calls, ['GET $old']);
        expect(calls.where((call) => call.startsWith('POST')), isEmpty);
        final draw = find.byKey(const ValueKey('map-building-draw'));
        expect(tester.getSize(draw).height, greaterThanOrEqualTo(44));
        expect(tester.getSize(draw).width, greaterThanOrEqualTo(44));
        await tester.tap(draw);
        await tester.pumpAndSettle();
        final classicChoice = find.byKey(const ValueKey('draw-classic'));
        expect(tester.getSize(classicChoice).height, greaterThanOrEqualTo(44));
        expect(tester.getSize(classicChoice).width, greaterThanOrEqualTo(44));
        expect(calls.where((call) => call.startsWith('POST')), isEmpty);
        await tester.tap(classicChoice);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
        expect(calls.where((call) => call.startsWith('POST')), ['POST $old']);
        expect(calls, contains('GET $beta'));
        // The running drawing has a clear progress scene; ready variants
        // regain the switch without starting another drawing.
        expect(find.byType(ConstructionSite), findsWidgets);
        ready = true;
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        Future<void> choose(String choice) async {
          final target = find.byKey(ValueKey('picture-choice-$choice'));
          await revealBuildingFact(tester,target);
          await tester.tap(target);
          await tester.pumpAndSettle();
        }
        for (final choice in ['photo','classic','beta']) {
          final target = find.byKey(ValueKey('picture-choice-$choice'));
          expect(tester.getSize(target).height, greaterThanOrEqualTo(44));
          expect(tester.getSize(target).width, greaterThanOrEqualTo(44));
        }
        await choose('beta');
        expect(find.text('Создано ИИ Бета · примерный вид'), findsOneWidget);
        final promptTarget = find.ancestor(of: find.text('Промпт'), matching: find.byType(TextButton));
        expect(tester.getSize(promptTarget).height, greaterThanOrEqualTo(44));
        expect(tester.getSize(promptTarget).width, greaterThanOrEqualTo(44));
        await revealBuildingFact(tester,find.text('Промпт'));
        await tester.tap(find.text('Промпт'));
        await tester.pumpAndSettle();
        expect(find.text('Новый промпт'), findsOneWidget);
        Navigator.of(tester.element(find.text('Новый промпт'))).pop();
        await tester.pumpAndSettle();
        await choose('classic');
        expect(find.text(_label), findsOneWidget);
        await revealBuildingFact(tester,find.text('Промпт'));
        await tester.tap(find.text('Промпт'));
        await tester.pumpAndSettle();
        expect(find.text('Старый промпт'), findsOneWidget);
        Navigator.of(tester.element(find.text('Старый промпт'))).pop();
        await tester.pumpAndSettle();
        await choose('photo');
        await choose('beta');
        expect(find.text('Создано ИИ Бета · примерный вид'), findsOneWidget);
        expect(calls.where((call) => call.startsWith('POST')), ['POST $old']);
        if(design=='glass') {
          // Allow native image codec work to finish; actual decoded variants
          // (not merely backend-ready bytes) determine swipe eligibility.
          final swipe=find.byKey(const ValueKey('ready-picture-swipe'));
          for(var i=0;i<8 && swipe.evaluate().isEmpty;i++) {
            await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:30)));
            await tester.pump(); await tester.pumpAndSettle();
          }
          expect(swipe,findsOneWidget);
          await Scrollable.ensureVisible(tester.element(find.byType(HousePicture)),alignment:0);
          await tester.pumpAndSettle();
          final before=List<String>.of(calls);
          final center=tester.getTopLeft(find.byType(HousePicture))+const Offset(195,180);
          await tester.dragFrom(center,const Offset(115,0)); await tester.pumpAndSettle();
          expect(tester.widget<HousePictureSwitch>(find.byType(HousePictureSwitch)).selected,PictureChoice.classic);
          await tester.dragFrom(center,const Offset(115,0)); await tester.pumpAndSettle();
          expect(tester.widget<HousePictureSwitch>(find.byType(HousePictureSwitch)).selected,PictureChoice.photo);
          await tester.dragFrom(center,const Offset(-115,0)); await tester.pumpAndSettle();
          expect(tester.widget<HousePictureSwitch>(find.byType(HousePictureSwitch)).selected,PictureChoice.classic);
          expect(calls,before,reason:'Swipe between decoded cached variants starts no read or paid write');
        }
      }, () => client);
    });
  }

  testWidgets('An existing classic drawing is kept when beta fails', (
    tester,
  ) async {
    final requests = <String>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      requests.add('${request.method} $path');
      if (path.endsWith('/beta')) {
        return http.Response('', request.method == 'POST' ? 502 : 204);
      }
      return http.Response.bytes(_png, 200);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        BlocProvider(
          create: (_) => AccountCubit(),
          child: MaterialApp(
            home: Scaffold(
              body: HousePicture(
                house: HouseData.fromJson({
                  'r_name': 'Дом',
                  'r_adress': 'Улица, дом 1',
                  'illustration': '/v1/illustration/0a1b?v=2',
                  'illustration_beta': '/v1/illustration/0a1b/beta?v=beta1',
                }),
                height: 260,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Фото'), findsNothing);
      expect(find.text(_label), findsOneWidget);
      expect(requests, [_get, 'GET /v1/illustration/0a1b/beta']);
      await pickDrawing(tester, 'beta');
      await tester.pumpAndSettle();
      expect(
        find.text('Не удалось подтвердить запуск. Проверьте состояние.'),
        findsOneWidget,
      );
      await tester.tap(find.text('ИИ'));
      await tester.pumpAndSettle();
      expect(find.text(_label), findsOneWidget);
      await tester.tap(find.text('ИИ Бета'));
      await tester.pumpAndSettle();
      expect(find.text('Рисунок пока недоступен'), findsOneWidget);
      expect(requests, [
        _get,
        'GET /v1/illustration/0a1b/beta',
        'POST /v1/illustration/0a1b/beta',
        'GET /v1/illustration/0a1b/beta',
      ]);
    }, () => client);
  });

  test('Live beta path survives replacement by a featured photo', () {
    final bundled = featuredHouses.first;
    final house = withPhoto(
      HouseData(
        name: bundled.name,
        address: bundled.address,
        lat: bundled.lat,
        lon: bundled.lon,
        illustration: '/v1/illustration/house?v=2',
        illustrationBeta: '/v1/illustration/house/beta?v=beta1',
      ),
    );
    expect(house.photo?.asset, bundled.photo?.asset);
    expect(house.illustrationBeta, '/v1/illustration/house/beta?v=beta1');
  });

  testWidgets('An older server offers just photo and classic drawing', (
    tester,
  ) async {
    await _show(tester, [200], photo: true, (requests) async {
      expect(find.text('Фото'), findsOneWidget);
      expect(find.text('ИИ'), findsOneWidget);
      expect(find.text('ИИ Бета'), findsNothing);
      await tester.tap(find.text('ИИ'));
      await tester.pumpAndSettle();
      expect(find.text(_label), findsOneWidget);
      expect(requests, [_get]);
    });
  });

  testWidgets('The scene stands still when motion is reduced', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ConstructionSite(stage: IllustrationStage.reviewing),
        ),
      ),
    );
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.text('Проверяю, видна ли уникальность'), findsOneWidget);
  });

  testWidgets('Removes all drawings with the right code', (tester) async {
    final codes = <Object?>[];
    final client = MockClient((request) async {
      expect(
        '${request.method} ${request.url.path}',
        'POST /v1/illustrations/reset',
      );
      final code = (json.decode(request.body) as Map)['code'];
      codes.add(code);
      return http.Response('{}', code == 'верный' ? 200 : 403);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => resetIllustrations(context),
              child: const Text('Сброс'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Сброс'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Удалить'));
      await tester.pumpAndSettle();
      expect(codes, isEmpty);
      await tester.enterText(find.byType(TextField), 'не тот');
      await tester.tap(find.text('Удалить'));
      await tester.pumpAndSettle();
      expect(find.text('Неверный код'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'верный');
      await tester.tap(find.text('Удалить'));
      await tester.pumpAndSettle();
      expect(find.text('Рисунки удалены'), findsOneWidget);
      expect(codes, ['не тот', 'верный']);
    }, () => client);
  });

  for(final existing in [false,true]){
    testWidgets('full map picture draw intent reads only until kind selected; existing=$existing', (tester) async {
      final full=ValueNotifier<bool>(false);
      final request=ValueNotifier<int>(0);
      addTearDown(full.dispose);addTearDown(request.dispose);
      var posts=0,gets=0;var shown=const SheetPicture();
      await http.runWithClient(()async{
        await tester.pumpWidget(BlocProvider(create:(_)=>AccountCubit(),child:MaterialApp(
          home:Scaffold(body:ValueListenableBuilder<bool>(valueListenable:full,builder:(_,expanded,child)=>
            expanded?BuildingSheetNavigator(rootTitle:'Дом',fullSettled:full,
              root:(_)=>HousePicture(house:_house(photo:true),height:260,sheetMode:true,
                sheetDrawRequest:request,sheetFullSettled:full,onSheetPicture:(value)=>shown=value)):const Text('Среднее'))),
        )));
        request.value=1;await tester.pumpAndSettle();
        expect(gets,0);expect(posts,0);expect(find.byType(HousePicture),findsNothing);
        full.value=true;await tester.pumpAndSettle();
        expect(gets,greaterThanOrEqualTo(1));expect(posts,0);
        if(existing){
          expect(find.byKey(const ValueKey('draw-classic')),findsNothing);
          expect(shown.path,isNotNull);expect(shown.caption,contains('ИИ'));
        }else{
          expect(find.byKey(const ValueKey('draw-classic')),findsOneWidget);
          expect(find.byType(BottomSheet),findsNothing);
          await tester.tap(find.byKey(const ValueKey('draw-classic')));
          await tester.pumpAndSettle();
          expect(posts,1);
          expect(shown.path,isNotNull);expect(shown.caption,contains('ИИ'));
        }
        expect(tester.takeException(),isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },()=>MockClient((r)async{
        if(r.url.path=='/v1/illustration/0a1b'){
          if(r.method=='POST'){posts++;return http.Response.bytes(_png,200);}
          expect(r.method,'GET');gets++;
          return existing||posts>0?http.Response.bytes(_png,200):http.Response('',204);
        }
        expect(r.method,'GET');
        return http.Response('',404);
      }));
    });
  }
  testWidgets('retained drawing polls only while the map full detent is settled', (tester) async {
    final gate=ValueNotifier<bool>(true),replacement=ValueNotifier<bool>(false);
    final gates=ValueNotifier<ValueNotifier<bool>>(gate);
    final request=ValueNotifier<int>(1);
    final drawing=<SheetPicture>[];
    addTearDown(gate.dispose);addTearDown(replacement.dispose);addTearDown(gates.dispose);addTearDown(request.dispose);
    var gets=0,posts=0;
    await http.runWithClient(()async{
      await tester.pumpWidget(BlocProvider(create:(_)=>AccountCubit(),child:MaterialApp(
        home:Scaffold(body:ValueListenableBuilder<ValueNotifier<bool>>(valueListenable:gates,
          builder:(_,active,child)=>BuildingSheetNavigator(rootTitle:'Дом',fullSettled:active,
          root:(_)=>HousePicture(house:_house(photo:true),height:260,sheetMode:true,
              sheetDrawRequest:request,sheetFullSettled:active,onSheetPicture:drawing.add)))))));
      await tester.pump();await tester.pump(const Duration(milliseconds:350));
      expect(gets,greaterThan(0));expect(posts,0);
      expect(find.byType(HousePictureSwitch),findsNothing,reason:'Running cat stage is never obscured by the sheet media selector');
      gate.value=false;await tester.pump();final paused=gets;
      await tester.pump(const Duration(seconds:12));expect(gets,paused);
      gates.value=replacement;await tester.pump();gate.value=true;await tester.pump();
      expect(gets,paused); // detached gate cannot restart hidden media
      replacement.value=true;await tester.pump();
      expect(gets,greaterThan(paused));expect(posts,0);
      replacement.value=false;await tester.pump();final pausedAgain=gets;
      await tester.pump(const Duration(seconds:12));expect(gets,pausedAgain);
      await tester.pumpWidget(const SizedBox.shrink());
    },()=>MockClient((r)async{
      if(r.method=='POST')posts++;
      if(r.url.path=='/v1/illustration/0a1b'){
        gets++;return http.Response('{"status":"drawing","stage":"painting"}',202);
      }
      return http.Response('',404);
    }));
  });

  testWidgets('late ready drawing bytes remain undecoded until full resumes', (tester) async {
    final full=ValueNotifier<bool>(true),request=ValueNotifier<int>(1);
    final pending=Completer<http.Response>();
    addTearDown(full.dispose);addTearDown(request.dispose);
    var reads=0;var shown=const SheetPicture();final posts=<http.Request>[];
    await http.runWithClient(()async{
      await tester.pumpWidget(BlocProvider(create:(_)=>AccountCubit(),child:MaterialApp(
        home:Scaffold(body:BuildingSheetNavigator(rootTitle:'Дом',fullSettled:full,
          root:(_)=>HousePicture(house:_house(photo:true),height:260,sheetMode:true,
            sheetDrawRequest:request,sheetFullSettled:full,onSheetPicture:(value)=>shown=value))))));
      await tester.pump();expect(reads,1);
      full.value=false;pending.complete(http.Response.bytes(_png,200));await tester.pump();
      expect(shown.path,isNull);
      await tester.pump(const Duration(seconds:12));expect(reads,1);expect(posts,isEmpty);
      full.value=true;await tester.pumpAndSettle();
      expect(shown.caption,contains('Создано ИИ'));expect(reads,1);
      expect(posts,isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },()=>MockClient((r)async{
      if(r.method=='POST')posts.add(r);
      if(r.url.path=='/v1/illustration/0a1b'){reads++;return pending.future;}
      return http.Response('',404);
    }));
  });

  testWidgets('sheet no-photo placeholder has accessible draw chooser and no charge on Back', (tester) async {
    final gate=ValueNotifier<bool>(true);addTearDown(gate.dispose);
    final reads=<http.Request>[];
    final first=Completer<http.Response>();
    await http.runWithClient(()async{
      await tester.pumpWidget(BlocProvider(create:(_)=>AccountCubit(),child:MaterialApp(
        home:Scaffold(body:BuildingSheetNavigator(rootTitle:'Дом',fullSettled:gate,
           root:(_)=>HousePicture(house:_house(),height:260,emptyHeight:194,sheetMode:true,sheetFullSettled:gate))))));
      await tester.pump();expect(find.text('Фото пока нет'),findsOneWidget);
      expect(find.byType(CupertinoActivityIndicator),findsWidgets);
      first.complete(http.Response('',204));await tester.pumpAndSettle();
      final draw=find.byKey(const ValueKey('draw-building'));
      expect(draw.hitTestable(),findsOneWidget);
      expect(tester.getSize(draw).height,greaterThanOrEqualTo(44));
      await tester.tap(draw);await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('draw-classic')),findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('building-sheet-step-back')));await tester.pumpAndSettle();
      expect(draw.hitTestable(),findsOneWidget);expect(reads.every((r)=>r.method=='GET'),isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },()=>MockClient((r)async{reads.add(r);return r.url.path=='/v1/illustration/0a1b'?first.future:http.Response('',404);}));
  });

  testWidgets('detached draw-intent notifier cannot open selector; new explicit intent remains read-only until kind chosen', (tester) async {
    final gate=ValueNotifier<bool>(true),first=ValueNotifier<int>(0),second=ValueNotifier<int>(0);
    final intents=ValueNotifier<ValueNotifier<int>>(first);
    addTearDown(gate.dispose);addTearDown(first.dispose);addTearDown(second.dispose);addTearDown(intents.dispose);
    final calls=<http.Request>[];var shown=const SheetPicture();
    await http.runWithClient(()async{
      await tester.pumpWidget(BlocProvider(create:(_)=>AccountCubit(),child:MaterialApp(
        home:Scaffold(body:ValueListenableBuilder<ValueNotifier<int>>(valueListenable:intents,
          builder:(_,signal,child)=>BuildingSheetNavigator(rootTitle:'Дом',fullSettled:gate,
            root:(_)=>HousePicture(house:_house(photo:true),height:260,sheetMode:true,
              sheetDrawRequest:signal,sheetFullSettled:gate,onSheetPicture:(value)=>shown=value)))))));
      await tester.pumpAndSettle();
      intents.value=second;await tester.pumpAndSettle();
      expect(tester.widget<HousePicture>(find.byType(HousePicture)).sheetDrawRequest,same(second));
      expect(shown.canDraw,isTrue);expect(find.byType(HousePictureSwitch),findsNothing);
      first.value=1;await tester.pumpAndSettle();expect(find.byKey(const ValueKey('draw-classic')),findsNothing);
      second.value=1;expect(tester.binding.hasScheduledFrame,isTrue,reason:'New draw intent schedules its own real frame');
      await tester.pump();await tester.pumpAndSettle();expect(find.byKey(const ValueKey('draw-classic')),findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('building-sheet-step-back')));await tester.pumpAndSettle();
      expect(calls.every((r)=>r.method=='GET'),isTrue);
      await tester.pumpWidget(const SizedBox.shrink());expect(tester.takeException(),isNull);
    },()=>MockClient((r)async{calls.add(r);return r.url.path=='/v1/illustration/0a1b'?http.Response('',204):http.Response('',404);}));
  });

  testWidgets('no-photo running sheet uses unobstructed cat media of a constant height, ready restores full selector', (tester) async {
    final gate=ValueNotifier<bool>(true),request=ValueNotifier<int>(1);
    addTearDown(gate.dispose);addTearDown(request.dispose);
    var ready=false;var shown=const SheetPicture();
    await http.runWithClient(()async{
      await tester.pumpWidget(BlocProvider(create:(_)=>AccountCubit(),child:MaterialApp(
        home:Scaffold(body:BuildingSheetNavigator(rootTitle:'Дом',fullSettled:gate,
          root:(_)=>SingleChildScrollView(child:HousePicture(house:_house(),height:303,emptyHeight:194,sheetMode:true,
            sheetDrawRequest:request,sheetFullSettled:gate,onSheetPicture:(value)=>shown=value)))))));
      await tester.pump();await tester.pump();await tester.pump(SteriaMotion.transition);await tester.pump(SteriaMotion.transition);
      expect(find.byType(HousePictureSwitch),findsNothing);
      expect(tester.getSize(find.byType(HousePicture)).height,closeTo(303,1));
      ready=true;await tester.pump(const Duration(seconds:3));await tester.pumpAndSettle();
      expect(shown.caption,contains('Создано ИИ'));
      expect(tester.getSize(find.byType(HousePicture)).height,greaterThanOrEqualTo(303));
      expect(tester.takeException(),isNull);await tester.pumpWidget(const SizedBox.shrink());
    },()=>MockClient((r)async{
      expect(r.method,'GET');
      if(r.url.path=='/v1/illustration/0a1b')return ready?http.Response.bytes(_png,200):http.Response('{"status":"drawing","stage":"painting"}',202);
      return http.Response('',404);
    }));
  });

  testWidgets('retained exact known-absent drawing status is not requested again on full reentry', (tester)async{
    final full=ValueNotifier<bool>(true);addTearDown(full.dispose);
    var reads=0;var shown=const SheetPicture();
    await http.runWithClient(()async{
      await tester.pumpWidget(BlocProvider(create:(_)=>AccountCubit(),child:MaterialApp(
        home:Scaffold(body:BuildingSheetNavigator(rootTitle:'Дом',fullSettled:full,
          root:(_)=>SingleChildScrollView(child:HousePicture(house:_house(photo:true),height:260,sheetMode:true,sheetFullSettled:full,onSheetPicture:(value)=>shown=value)))))));
      await tester.pumpAndSettle();
      expect(reads,1);expect(shown.canDraw,isTrue);expect(find.byType(HousePictureSwitch),findsNothing);
      for(var i=0;i<3;i++){full.value=false;await tester.pump();full.value=true;await tester.pumpAndSettle();}
      expect(reads,1,reason:'Unchanged available/absent status stays cached until an actual revision');
      expect(shown.canDraw,isTrue);expect(find.byType(HousePictureSwitch),findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());expect(tester.takeException(),isNull);
    },()=>MockClient((r)async{
      expect(r.method,'GET');
      if(r.url.path=='/v1/illustration/0a1b'){reads++;return http.Response('',204);}
      return http.Response('',404);
    }));
  });

  testWidgets('sheet media cache survives lazy full-card scroll away and back', (tester)async{
    final full=ValueNotifier<bool>(true),scroll=ScrollController();
    addTearDown(full.dispose);addTearDown(scroll.dispose);var reads=0;var shown=const SheetPicture();
    await http.runWithClient(()async{
      await tester.pumpWidget(BlocProvider(create:(_)=>AccountCubit(),child:MaterialApp(
        home:Scaffold(body:BuildingSheetNavigator(rootTitle:'Дом',fullSettled:full,
          root:(_)=>ListView(controller:scroll,cacheExtent:0,children:[
            HousePicture(house:_house(photo:true),height:260,sheetMode:true,sheetFullSettled:full,onSheetPicture:(value)=>shown=value),
            const SizedBox(height:1200,child:Text('Сведения')),
          ]))))));
      await tester.pumpAndSettle();expect(reads,1);
      scroll.jumpTo(800);await tester.pumpAndSettle();
      scroll.jumpTo(0);await tester.pumpAndSettle();expect(reads,1);
      expect(shown.canDraw,isTrue);
      await tester.pumpWidget(const SizedBox.shrink());expect(tester.takeException(),isNull);
    },()=>MockClient((r)async{
      expect(r.method,'GET');if(r.url.path=='/v1/illustration/0a1b'){reads++;return http.Response('',204);}
      return http.Response('',404);
    }));
  });

  testWidgets('a drawing already read by the floating card is shown in full at once without another read', (tester) async {
    final full=ValueNotifier<bool>(true);addTearDown(full.dispose);
    final calls=<http.Request>[];var shown=const SheetPicture();
    await http.runWithClient(()async{
      await tester.pumpWidget(BlocProvider(create:(_)=>AccountCubit(),child:MaterialApp(
        home:Scaffold(body:BuildingSheetNavigator(rootTitle:'Дом',fullSettled:full,
          root:(_)=>HousePicture(house:_house(),height:303,sheetMode:true,sheetFullSettled:full,
            readyDrawings:{PictureChoice.classic:_png},onSheetPicture:(value)=>shown=value))))));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('decoded-drawing-frame')).evaluate().length+find.byType(Image).evaluate().length,greaterThan(0));
      expect(shown.caption,contains('Создано ИИ'));expect(shown.path,isNotNull);
      expect(calls.where((r)=>r.url.path=='/v1/illustration/0a1b'),isEmpty);
      expect(calls.where((r)=>r.method!='GET'),isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());expect(tester.takeException(),isNull);
    },()=>MockClient((r)async{calls.add(r);return http.Response('',404);}));
  });
}
