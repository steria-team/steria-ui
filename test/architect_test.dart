import 'package:steriaf/ui/widgets/press_feedback.dart';

import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_architect_page.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/pages/architect_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';
import 'package:steriaf/ui/widgets/building_detail_page.dart';

import 'launch.dart';
import 'building_detail_navigation.dart';

final _works = [
  for (var i = 1; i <= 60; i++)
    {
      'r_name': i == 2 ? '' : 'Работа $i',
      'r_adress': '190000, г.Санкт-Петербург, Улица, дом $i, литера А',
      'r_architect': 'Монферран О., ТП серия 137',
      'r_years_string': '${1800 + i}',
      'illustration': '/v1/illustration/$i',
    },
];

/// Runs [body] with a backend that knows the works and nothing else.
Future<void> _withBackend(
  Future<void> Function(List<http.Request> requests) body, {
  int Function()? status,
  http.Response? biography,
}) {
  final requests = <http.Request>[];
  return http.runWithClient(
    () => body(requests),
    () => MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v1/architect/biography' && biography != null)
        return biography;
      if (request.url.path != '/v1/architect') return http.Response('', 404);
      return http.Response.bytes(
        utf8.encode(json.encode({'works': _works})),
        status?.call() ?? 200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }),
  );
}

Future<void> _openWorks(
  WidgetTester tester, {
  VoidCallback? beforeArchitect,
}) async {
  await tester.tap(find.text('Исаакиевский собор'));
  await tester.pumpAndSettle();
  final name = find.text('Монферран О.');
  await Scrollable.ensureVisible(tester.element(name), alignment: .25);
  await tester.pumpAndSettle();
  final target = find.ancestor(
    of: name,
    matching: find.byType(SteriaPressable),
  );
  expect(tester.getSize(target).height, greaterThanOrEqualTo(44));
  expect(tester.getSize(target).width, greaterThanOrEqualTo(44));
  beforeArchitect?.call();
  await tester.tap(name);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('A tap on the architect opens the works', (tester) async {
    await _withBackend((requests) async {
      await launch(tester);
      var initialDrawingReads = 0;
      await _openWorks(
        tester,
        beforeArchitect: () {
          initialDrawingReads = requests
              .where((r) => r.url.path.contains('illustration'))
              .length;
        },
      );
      expect(find.byType(GlassArchitectPage), findsOneWidget);
      expect(
        requests
            .singleWhere((it) => it.url.path == '/v1/architect')
            .url
            .queryParameters,
        {'name': 'Монферран О.'},
      );
      expect(find.text('Зданий в базе: 60'), findsOneWidget);
      expect(find.text('Улица, 1\n1801'), findsOneWidget);
      // Without a name the address is the title.
      expect(find.text('Улица, 2'), findsOneWidget);
      expect(find.text('1802'), findsOneWidget);
      // Only what is in sight is built, and nothing is drawn by the AI.
      expect(
        tester.widgetList(find.byType(HouseThumbnail)).length,
        lessThan(20),
      );
      expect(
        requests.where((it) => it.url.path.contains('illustration')),
        hasLength(initialDrawingReads),
      );
      expect(requests.where((it) => it.method == 'POST'), isEmpty);
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.tap(find.text('Работа 1'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<GlassHousePage>(find.byType(GlassHousePage)).house.name,
        'Работа 1',
      );
      // A standard design is not an architect.
      await tester.ensureVisible(find.text('ТП серия 137'));
      expect(
        find.ancestor(
          of: find.text('ТП серия 137'),
          matching: find.byType(SteriaPressable),
        ),
        findsNothing,
      );

      await tester.tap(find.byIcon(CupertinoIcons.chevron_back));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CupertinoIcons.chevron_back));
      await tester.pumpAndSettle();
      expect(find.byType(GlassArchitectPage), findsNothing);
      expect(find.byType(GlassHousePage), findsOneWidget);
    });
  });

  testWidgets('The previous design opens the works too', (tester) async {
    SharedPreferences.setMockInitialValues({'appearance.design': 'classic'});
    await _withBackend((requests) async {
      await launch(tester, width: 600);
      await _openWorks(tester);
      expect(find.byType(ArchitectPage), findsOneWidget);
      await tester.tap(find.text('Работа 1'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<HousePage>(find.byType(HousePage)).houseData.name,
        'Работа 1',
      );
      await tester.tap(find.byKey(const ValueKey('building-sheet-back')));
      await tester.pumpAndSettle();
      expect(find.byType(ArchitectPage), findsOneWidget);
      await tester.tap(find.byIcon(CupertinoIcons.chevron_back));
      await tester.pumpAndSettle();
      expect(find.byType(ArchitectPage), findsNothing);
      expect(
        tester.widget<HousePage>(find.byType(HousePage)).houseData.name,
        'Исаакиевский собор',
      );
      expect(
        requests.where((r) => r.url.path == '/v1/architect'),
        hasLength(1),
      );
      expect(requests.where((r) => r.method == 'POST'), isEmpty);
    });
  });

  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design Escape returns sources, architect and building one visible route at a time',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
        });
        const intro = 'Архитектор родом из Франции.';
        const complete = '$intro\n\nПодтверждённые проекты и работы.';
        final answer = http.Response.bytes(
          utf8.encode(
            json.encode({
              'full_name': 'Огюст Монферран',
              'years': '1786–1858',
              'text': complete,
              'sources': ['https://a.example/biography'],
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
        await _withBackend((requests) async {
          await launch(tester);
          await _openWorks(tester);
          final architect = find.byType(
            design == 'glass' ? GlassArchitectPage : ArchitectPage,
          );
          expect(architect, findsOneWidget);
          await tester.tap(find.text('Читать полностью'));
          await tester.pumpAndSettle();
          expect(find.text(complete), findsOneWidget);
          await tester.tap(find.text('Источники'));
          await tester.pumpAndSettle();
          expect(find.text('Источники биографии'), findsOneWidget);
          expect(find.text('a.example'), findsOneWidget);
          // Keyboard use after a pointer-opened route must stay in that route.
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.text('Источники биографии'), findsNothing);
          expect(architect, findsOneWidget);
          expect(
            find.text(complete),
            findsOneWidget,
            reason: 'Returning preserves the expanded biography',
          );
          expect(find.text('Свернуть'), findsOneWidget);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(architect, findsNothing);
          expect(find.byType(BuildingDetailPage), findsOneWidget);
          await openBuildingSupplement(tester);
          expect(
            find.byKey(const ValueKey('building-supplement-body')),
            findsOneWidget,
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('building-supplement-body')),
            findsNothing,
          );
          expect(
            find.byType(BuildingDetailPage),
            findsOneWidget,
            reason: 'A sheet consumes Escape before the underlying building',
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.byType(BuildingDetailPage), findsNothing);
          expect(find.byType(EditableText), findsOneWidget);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.byType(EditableText), findsOneWidget);
          expect(requests.where((r) => r.method == 'POST'), isEmpty);
          expect(
            requests.where((r) => r.url.path == '/v1/architect/biography'),
            hasLength(1),
          );
          expect(tester.takeException(), isNull);
        }, biography: answer);
      },
    );
  }

  testWidgets('Loading can be repeated, and there may be no works', (
    tester,
  ) async {
    var status = 500;
    await _withBackend(status: () => status, (requests) async {
      await launch(tester);
      await _openWorks(tester);
      final retry = find.textContaining('Повторить');
      status = 404;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(retry, findsNothing);
      expect(find.text('Других работ в базе пока нет'), findsOneWidget);
    });
  });

  test('Names of architects', () {
    expect(architectNames('Гоген А. И. фон, Миллер Ф. Л.; Оль А. А.,'), [
      'Гоген А. И. фон',
      'Миллер Ф. Л.',
      'Оль А. А.',
    ]);
    for (final name in ['ТП', 'ТП серия 137', 'не установлен', 'Неизвестен']) {
      expect(hasWorks(name), isFalse, reason: name);
    }
    for (final name in ['Сюзор П. Ю.', 'Ленпроект', 'Тпрунов А.']) {
      expect(hasWorks(name), isTrue, reason: name);
    }
  });
}
