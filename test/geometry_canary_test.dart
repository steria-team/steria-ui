import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/geometry_canary.dart';
import 'package:steriaf/ui/widgets/geometry_canary_panel.dart';
import 'package:steriaf/ui/widgets/construction_site.dart';
import 'package:steriaf/ui/widgets/picture_viewer.dart';

import 'launch.dart';
import 'metropolises_test.dart' as fixture;
import 'city_photo_parity_test.dart' as photo;

const city = GeometryCanaryRepository.city;
const target = GeometryCanaryRepository.feature;
const route =
    '/v1/illustration/${GeometryCanaryRepository.imageId}/geometry-canary';
final png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);
Map<String, dynamic> status(
  String phase, {
  bool available = false,
  bool expired = false,
  String? stage,
  String? reason,
}) => {
  'available': available,
  'status': phase,
  'reserve_milli_rub': 110000,
  'deadline': DateTime.now()
      .add(Duration(hours: expired ? -1 : 2))
      .toUtc()
      .toIso8601String(),
  if (stage != null) 'stage': stage,
  if (reason != null) 'reason': reason,
};
Map<String, dynamic> house({String id = target}) =>
    photo.house(city, photo: true, id: id);
Map<String, dynamic> detail({String id = target}) => {
  ...fixture.detail(city),
  'id': id,
  'house': house(id: id),
};
Future<void> openCard(
  WidgetTester tester, {
  required String design,
  required double width,
  String? session = 'owner',
}) async {
  SharedPreferences.setMockInitialValues({
    'appearance.design': design,
    'appearance.animations': false,
    'location.city': city,
    'location.cities': json.encode(photo.catalog()),
    if (session != null) 'account.session': session,
  });
  await launch(tester, width: width, loadCities: true);
  await tester.tap(find.text('Parity bangkok').first);
  await tester.pumpAndSettle();
}

Future<void> reveal(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty)
    await tester.scrollUntilVisible(
      target,
      180,
      scrollable: find.byType(Scrollable).first,
    );
  await tester.ensureVisible(target.first);
  await tester.pumpAndSettle();
}

http.Response baseline(http.Request r, {String id = target}) {
  if (r.url.path == '/v1/cities') return fixture.jsonResponse(photo.catalog());
  if (r.url.path == '/v1/city/houses')
    return fixture.jsonResponse({
      'houses': [house(id: id)],
      'total': 1,
    });
  if (r.url.path == '/v1/feature/$id')
    return fixture.jsonResponse(detail(id: id));
  if (r.url.path.startsWith('/v1/photo/')) return http.Response.bytes(png, 200);
  return http.Response('', 404);
}

void checkAuthorization(http.Request r) {
  expect(r.headers['Authorization'], 'Bearer owner');
  expect(r.url.queryParameters, {'city': city, 'feature_id': target});
}

void main() {
  test('capability requires exact reserve and absent state, deadline, typed status', () {
    expect(
      GeometryCanaryStatus.tryParse(status('absent', available: true))
          ?.canStart,
      isTrue,
    );
    expect(
      GeometryCanaryStatus.tryParse(status('ready', available: true))?.canStart,
      isFalse,
    );
    expect(
      GeometryCanaryStatus.tryParse(
        status('absent', available: true, expired: true),
      )?.canStart,
      isFalse,
    );
    expect(
      GeometryCanaryStatus.tryParse({
        ...status('absent', available: true),
        'reserve_milli_rub': 1000,
      }),
      isNull,
    );
    expect(GeometryCanaryStatus.tryParse(status('bogus')), isNull);
    expect(
      GeometryCanaryStory.tryParse({
        'geometry_canary': true,
        'outcome': 'ready',
        'photos': 1,
        'prompt': 'Prompt',
      })?.photos,
      1,
    );
    expect(
      GeometryCanaryStory.tryParse({'outcome': 'ready', 'photos': 1}),
      isNull,
    );
  });
  test(
    'provider usage is optional and never interprets missing reports as tokens',
    () {
      expect(GeometryCanaryUsage.tryParse(null), isNull);
      expect(
        GeometryCanaryUsage.tryParse({
          'vision_calls': 1,
          'vision_usage_reports': 2,
          'input_tokens': 1,
          'output_tokens': 1,
          'art_calls': 1,
        }),
        isNull,
      );
      final usage = GeometryCanaryUsage.tryParse({
        'vision_calls': 2,
        'vision_usage_reports': 0,
        'input_tokens': 0,
        'output_tokens': 0,
        'art_calls': 1,
      })!;
      expect(usage.visionReports, 0);
      expect(usage.visionCalls, 2);
    },
  );
  for (final (design, width) in [('glass', 320.0), ('classic', 390.0)]) {
    testWidgets(
      '$design: exact owner GPO control only, one POST, actual cat and isolated image/story',
      (tester) async {
        final requests = <http.Request>[];
        final pending = Completer<http.Response>();
        var started = false, ready = false;
        await http.runWithClient(
          () async {
            await openCard(tester, design: design, width: width);
            expect(
              find.byKey(const ValueKey('picture-choice-photo')),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('picture-choice-beta')),
              findsOneWidget,
            );
            final action = find.text('Создать Контрольную Бету · резерв 110 ₽');
            await reveal(tester, action);
            expect(requests.where((r) => r.method == 'POST'), isEmpty);
            await tester.tap(action);
            await tester.pumpAndSettle();
            expect(find.text('Отправляю запрос…'), findsOneWidget);
            expect(requests.where((r) => r.method == 'POST'), hasLength(1));
            pending.complete(
              http.Response('{"status":"drawing","stage":"painting"}', 202),
            );
            await tester.pumpAndSettle();
            expect(find.byType(ConstructionSite), findsOneWidget);
            expect(find.text('Рисую здание'), findsOneWidget);
            expect(action, findsNothing);
            ready = true;
            await tester.pump(const Duration(seconds: 3));
            await tester.pumpAndSettle();
            final view = find.byKey(const ValueKey('geometry-canary-image'));
            await reveal(tester, view);
            await tester.tap(view);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));
            expect(find.byType(PictureViewer), findsOneWidget);
            expect(
              find.text('Контрольная Бета · примерный вид, не фото'),
              findsWidgets,
            );
            Navigator.of(tester.element(find.byType(PictureViewer))).pop();
            await tester.pumpAndSettle();
            final story = find.text('История контрольной генерации');
            await reveal(tester, story);
            await tester.tap(story);
            await tester.pumpAndSettle();
            expect(
              find.text('Как нарисована Контрольная Бета'),
              findsOneWidget,
            );
            expect(find.text('Exact prompt'), findsOneWidget);
            expect(
              find.text('Отчёт провайдера (не фактические расходы)'),
              findsOneWidget,
            );
            expect(find.text('Отчёты по токенам: 1 из 2.'), findsOneWidget);
            expect(find.text('Источник: Supanut Arunoprayote'), findsWidgets);
            expect(requests.where((r) => r.method == 'POST'), hasLength(1));
            expect(
              requests.where(
                (r) =>
                    r.url.path.startsWith('/v1/illustration/') &&
                    !r.url.path.contains('/geometry-canary'),
              ),
              isEmpty,
            );
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            requests.add(r);
            if (r.url.path.startsWith(route)) {
              checkAuthorization(r);
              if (r.url.path == '$route/status')
                return fixture.jsonResponse(
                  ready
                      ? status('ready')
                      : started
                      ? status('drawing', stage: 'painting')
                      : status('absent', available: true),
                );
              if (r.url.path == '$route/story')
                return fixture.jsonResponse({
                  'geometry_canary': true,
                  'outcome': 'ready',
                  'photos': 1,
                  'prompt': 'Exact prompt',
                  'unique': 'Source facade',
                  'canary_usage': {
                    'vision_calls': 2,
                    'vision_usage_reports': 1,
                    'input_tokens': 140,
                    'output_tokens': 70,
                    'art_calls': 1,
                  },
                });
              if (r.method == 'POST') {
                started = true;
                return pending.future;
              }
              return http.Response.bytes(png, 200);
            }
            return baseline(r);
          }),
        );
      },
    );
  }
  for (final (session, id, code) in [
    ('visitor', target, 403),
    (null, target, 401),
    ('owner', 'bangkok-osm-way-42', 403),
  ]) {
    testWidgets('no control for session=$session target=$id', (tester) async {
      final requests = <http.Request>[];
      await http.runWithClient(
        () async {
          await openCard(tester, design: 'glass', width: 320, session: session);
          final panel = find.byType(GeometryCanaryPanel);
          // Force the ordinary long card's supplemental panel into view.
          if (panel.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              find.text('Об источниках и данных'),
              180,
              scrollable: find.byType(Scrollable).first,
            );
          }
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('geometry-canary-panel')),
            findsNothing,
          );
          expect(
            requests.where((r) => r.url.path == '$route/status'),
            hasLength(session == 'visitor' && id == target ? 1 : 0),
          );
          expect(requests.where((r) => r.method == 'POST'), isEmpty);
        },
        () => MockClient((r) async {
          requests.add(r);
          if (r.url.path.startsWith(route)) return http.Response('', code);
          return baseline(r, id: id);
        }),
      );
    });
  }
  for (final failure in [429, 502, 0]) {
    testWidgets(
      'owner canary failure $failure never resubmits; check GET only',
      (tester) async {
        final requests = <http.Request>[];
        await http.runWithClient(
          () async {
            await openCard(tester, design: 'classic', width: 390);
            final action = find.text('Создать Контрольную Бету · резерв 110 ₽');
            await reveal(tester, action);
            await tester.tap(action);
            await tester.pumpAndSettle();
            expect(action, findsNothing);
            final check = find.text('Проверить состояние контрольной Беты');
            await reveal(tester, check);
            await tester.tap(check);
            await tester.pumpAndSettle();
            expect(requests.where((r) => r.method == 'POST'), hasLength(1));
            expect(action, findsNothing);
          },
          () => MockClient((r) async {
            requests.add(r);
            if (r.url.path.startsWith(route)) {
              checkAuthorization(r);
              if (r.method == 'POST') {
                if (failure == 0) throw http.ClientException('offline');
                return http.Response('', failure);
              }
              return fixture.jsonResponse(status('absent', available: true));
            }
            return baseline(r);
          }),
        );
      },
    );
  }
  testWidgets('ready result still readable after deadline; never new start', (
    tester,
  ) async {
    final calls = <http.Request>[];
    await http.runWithClient(
      () async {
        await openCard(tester, design: 'glass', width: 320);
        final panel = find.byKey(const ValueKey('geometry-canary-panel'));
        await reveal(tester, panel);
        expect(
          find.text('Создать Контрольную Бету · резерв 110 ₽'),
          findsNothing,
        );
        expect(
          find.bySemanticsLabel('Открыть контрольный рисунок целиком'),
          findsOneWidget,
        );
        expect(calls.where((r) => r.method == 'POST'), isEmpty);
      },
      () => MockClient((r) async {
        calls.add(r);
        if (r.url.path.startsWith(route)) {
          checkAuthorization(r);
          if (r.url.path.endsWith('/status'))
            return fixture.jsonResponse(status('ready', expired: true));
          return http.Response.bytes(png, 200);
        }
        return baseline(r);
      }),
    );
  });
  testWidgets('stopped pilot does not offer control generation', (
    tester,
  ) async {
    final calls = <http.Request>[];
    await http.runWithClient(
      () async {
        await openCard(tester, design: 'glass', width: 320);
        final panel = find.byKey(const ValueKey('geometry-canary-panel'));
        await reveal(tester, panel);
        expect(
          find.text('Пилот остановлен: контрольная генерация недоступна.'),
          findsOneWidget,
        );
        expect(
          find.text('Создать Контрольную Бету · резерв 110 ₽'),
          findsNothing,
        );
        expect(calls.where((r) => r.method == 'POST'), isEmpty);
      },
      () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == '$route/status') {
          checkAuthorization(r);
          return fixture.jsonResponse(
            status('absent', reason: 'night_stopped'),
          );
        }
        return baseline(r);
      }),
    );
  });
}
