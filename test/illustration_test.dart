import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/ui/widgets/construction_site.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/reset_illustrations.dart';

import 'launch.dart';

/// A PNG of one pixel.
final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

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
        utf8.encode(json.encode({
          'prompt': 'Дом с башней',
          'unique': 'Башня на углу',
          'photos': 3,
        })),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (request.url.path == '/v1/auth') {
      return http.Response('{"providers":["yandex"]}', 200);
    }
    sessions.add(request.headers['Authorization']);
    final answer = answers[requests.length.clamp(0, answers.length - 1)];
    requests.add('${request.method} ${request.url.path}');
    return switch (answer) {
      final String stage => http.Response(
          json.encode({'status': 'drawing', 'stage': stage}), 202),
      200 => http.Response.bytes(_png, 200),
      -429 => http.Response('{"limit":"visitor"}', 429),
      final int status => http.Response('', status),
      _ => throw http.ClientException('offline'),
    };
  });
  return http.runWithClient(() async {
    await tester.pumpWidget(BlocProvider(
        create: (_) => account ?? AccountCubit(),
        child: MaterialApp(
            home: Scaffold(
                body: HousePicture(house: _house(photo: photo), height: 260)))));
    await tester.pump();
    await tester.pump();
    await body(requests);
  }, () => client);
}

/// The headers that tell the backend who asks.
final sessions = <String?>[];

const _get = 'GET /v1/illustration/0a1b';
const _post = 'POST /v1/illustration/0a1b';

void main() {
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

  testWidgets('A lost start response is uncertain and checks without submitting again',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _show(tester, [204, null, 'painting', 200], (requests) async {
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
  });

  testWidgets('A finished drawing is seen whole, a photo keeps its height',
      (tester) async {
    await _show(tester, [200], photo: true, (requests) async {
      final size = tester.getSize(find.byType(HousePicture));
      expect(size.height, 260);
      await tester.tap(find.text('ИИ'));
      await tester.pumpAndSettle();
      final whole = tester.getSize(find.byType(HousePicture)).height;
      expect(whole, greaterThan(300));
      final picture = tester.widget<Image>(find.descendant(
          of: find.byType(HousePicture), matching: find.byWidgetPredicate(
              (widget) => widget is Image && widget.image is MemoryImage)));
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
      expect(requests, [_get, _post]);
      expect(sessions, [null, 'Bearer old']);
      // The session has ended.
      expect(account.state.signedIn, false);
      await tester.tap(find.text('Войти через Яндекс'));
      await tester.pump();
      expect(left.single.path, '/v1/auth/start');
    }, account: account);
  });

  testWidgets('Tells the limit of the visitor from the limit of all',
      (tester) async {
    await _show(tester, [204, -429], (_) async {
      await tester.pumpAndSettle();
      expect(find.text('Ваши рисунки на сегодня закончились'), findsOneWidget);
    });
  });

  testWidgets('Starts a drawing, tells the stages and shows the prompt',
      (tester) async {
    // Losing the network while waiting is not the end.
    await _show(tester, [204, 'queued', 'searching', null, 'painting', 200],
        (requests) async {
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
        expect(find.text(text), findsOneWidget);
        expect(find.text(_label), findsNothing);
        await tester.pump(const Duration(minutes: 1));
        expect(requests, hasLength(answers.length));
      });
    });
  }

  testWidgets('Closing the page stops the questions', (tester) async {
    await _show(tester, ['queued'], (requests) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
      expect(requests, hasLength(1));
    });
  });

  testWidgets('A house with a photo is drawn once and only when asked',
      (tester) async {
    await _show(tester, [204, 'queued', 200], photo: true, (requests) async {
      await tester.pump(const Duration(minutes: 1));
      expect(requests, isEmpty);
      await tester.tap(find.text('ИИ'));
      await tester.pump();
      await tester.pump();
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
          if (request.method == 'POST') started = true;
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
        expect(calls, isEmpty);
        await tester.tap(find.text('ИИ'));
        await tester.pump();
        await tester.pump();
        expect(calls, ['GET $old', 'POST $old']);
        expect(find.text('ИИ Бета'), findsOneWidget);
        await tester.tap(find.text('ИИ Бета'));
        await tester.pump();
        await tester.pump();
        expect(calls, contains('GET $beta'));
        ready = true;
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(find.text('Создано ИИ Бета · примерный вид'), findsOneWidget);
        await tester.tap(find.text('Промпт'));
        await tester.pumpAndSettle();
        expect(find.text('Новый промпт'), findsOneWidget);
        Navigator.of(tester.element(find.text('Новый промпт'))).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.text('ИИ'));
        await tester.pumpAndSettle();
        expect(find.text(_label), findsOneWidget);
        await tester.tap(find.text('Промпт'));
        await tester.pumpAndSettle();
        expect(find.text('Старый промпт'), findsOneWidget);
        Navigator.of(tester.element(find.text('Старый промпт'))).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('picture-choice-photo')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('ИИ Бета'));
        await tester.pumpAndSettle();
        expect(find.text('Создано ИИ Бета · примерный вид'), findsOneWidget);
        expect(calls.where((call) => call.startsWith('POST')), ['POST $old']);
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
      await tester.tap(find.text('ИИ Бета'));
      await tester.pumpAndSettle();
      expect(find.text('Рисунок не получился'), findsOneWidget);
      await tester.tap(find.text('ИИ'));
      await tester.pumpAndSettle();
      expect(find.text(_label), findsOneWidget);
      await tester.tap(find.text('ИИ Бета'));
      await tester.pumpAndSettle();
      expect(find.text('Рисунок не получился'), findsOneWidget);
      expect(requests, [
        _get,
        'GET /v1/illustration/0a1b/beta',
        'POST /v1/illustration/0a1b/beta',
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
    await tester.pumpWidget(const MediaQuery(
      data: MediaQueryData(disableAnimations: true),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: ConstructionSite(stage: IllustrationStage.reviewing),
      ),
    ));
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.text('Проверяю, видна ли уникальность'), findsOneWidget);
  });

  testWidgets('Removes all drawings with the right code', (tester) async {
    final codes = <Object?>[];
    final client = MockClient((request) async {
      expect('${request.method} ${request.url.path}',
          'POST /v1/illustrations/reset');
      final code = (json.decode(request.body) as Map)['code'];
      codes.add(code);
      return http.Response('{}', code == 'верный' ? 200 : 403);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => resetIllustrations(context),
            child: const Text('Сброс'),
          ),
        ),
      ));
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
}
