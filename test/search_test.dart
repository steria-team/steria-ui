import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/suggest/suggest.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/glass/glass_search_bar.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/search/house_search.dart';

import 'launch.dart';

const zinger = 'г.Санкт-Петербург, Невский проспект, дом 28, литера А';

/// Answers like the backend and keeps the requests.
class Backend {
  final requests = <String>[];
  Duration delay = Duration.zero;

  late final client = MockClient((request) async {
    final query = request.url.queryParameters;
    final text = query['q'] ?? query['address']!;
    requests.add('${request.url.path} $text');
    await Future<void>.delayed(delay);
    if (request.url.path == '/v1/suggest') {
      return _json({
        'suggestions': [
          if (text == 'нев')
            _item('street', 'Невский проспект', '', 'Невский проспект, '),
          if (text.startsWith('Невский проспект, '))
            _item('house', 'Невский проспект, 28', 'Дом Зингера', zinger),
          if (text == 'зингер')
            _item('house', 'Дом Зингера', 'Невский проспект, 28', zinger),
        ],
      });
    }
    return text == zinger
        ? _json({'r_name': 'Дом Зингера', 'r_adress': zinger})
        : http.Response('{}', 500);
  });

  static Map<String, String> _item(
          String type, String title, String subtitle, String query) =>
      {'type': type, 'title': title, 'subtitle': subtitle, 'query': query};

  static http.Response _json(Object body) =>
      http.Response.bytes(utf8.encode(json.encode(body)), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
}

void main() {
  late Backend backend;
  setUp(() => backend = Backend());

  test(
    'an earlier answer for the same search cannot replace a newer one',
    () async {
      final first = Completer<http.Response>(),
          second = Completer<http.Response>();
      final firstSent = Completer<void>(), secondSent = Completer<void>();
      final cubit = SuggestCubit();
      addTearDown(cubit.close);
      http.Response answer(String title) => Backend._json({
        'suggestions': [Backend._item('house', title, '', 'нев')],
      });
      await http.runWithClient(
        () async {
          cubit.type('нев');
          await firstSent.future;
          cubit.type('линия');
          cubit.type('нев');
          await secondSent.future;
          final latest = cubit.stream.firstWhere((state) => !state.loading);
          second.complete(answer('Новый ответ'));
          await latest;
          expect(cubit.state.items.single.title, 'Новый ответ');
          first.complete(answer('Устаревший ответ'));
          await Future<void>.delayed(Duration.zero);
          expect(cubit.state.items.single.title, 'Новый ответ');
          cubit.type('');
          cubit.type('нев');
          expect(cubit.state.items.single.title, 'Новый ответ');
          expect(cubit.state.loading, isFalse);
        },
        () => MockClient((request) {
          expect(request.url.queryParameters['q'], 'нев');
          if (!firstSent.isCompleted) {
            firstSent.complete();
            return first.future;
          }
          secondSent.complete();
          return second.future;
        }),
      );
    },
  );

  for (final design in ['glass', 'classic']) {
    void testSearch(String name, Future<void> Function(WidgetTester) body) {
      testWidgets('$design: $name', (tester) async {
        SharedPreferences.setMockInitialValues({'appearance.design': design});
        await http.runWithClient(() async {
          await launch(tester, width: 600);
          await body(tester);
        }, () => backend.client);
      });
    }

    final field = find.byType(EditableText);
    final housePage = design == 'glass'
        ? find.byType(GlassHousePage)
        : find.byType(HousePage);
    String typed(WidgetTester tester) =>
        tester.widget<EditableText>(field).controller.text;
    Future<void> enter(WidgetTester tester, String text) async {
      await tester.enterText(field, text);
      await tester.pump(SuggestCubit.pause);
      await tester.pumpAndSettle();
    }

    testSearch('a street goes into the field, then a house opens',
        (tester) async {
      await enter(tester, 'нев');
      await tester.tap(find.text('Невский проспект'));
      await tester.pump(SuggestCubit.pause);
      await tester.pumpAndSettle();
      expect(typed(tester), 'Невский проспект, ');
      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);

      // The home page behind the suggestions has a card with this address too.
      await tester.tap(find.text('Невский проспект, 28').last);
      await tester.pumpAndSettle();
      expect(backend.requests, contains('/v1/house $zinger'));
      expect(housePage, findsOneWidget);
    });

    testSearch('the search key opens the first building with that name',
        (tester) async {
      await enter(tester, 'зингер');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(housePage, findsOneWidget);
    });

    testSearch('an unknown address gives an error until the text changes',
        (tester) async {
      await enter(tester, 'Нет такой 1');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text(searchErrorText), findsOneWidget);
      await enter(tester, 'Нет такой');
      expect(find.text(searchErrorText), findsNothing);
    });

    testSearch('fast typing sends one request, and clearing drops its answer',
        (tester) async {
      backend.delay = const Duration(seconds: 1);
      for (final text in ['н', 'не', 'нев']) {
        await tester.enterText(field, text);
        await tester.pump(const Duration(milliseconds: 50));
      }
      // The first 150ms of typing has no flashing indicator.
      expect(find.text('Загружаю подсказки…'), findsNothing);
      await tester.pump(SuggestCubit.pause);
      expect(backend.requests, ['/v1/suggest нев']);
      // Slow reads expose a static phase label instead of an endless spinner.
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Загружаю подсказки…'), findsOneWidget);
      final oldSpinner = design == 'glass'
          ? find.descendant(
              of: find.byType(GlassSearchBar),
              matching: find.byType(CupertinoActivityIndicator))
          : find.byType(LinearProgressIndicator);
      expect(oldSpinner, findsNothing);

      await tester.tap(find.byIcon(design == 'glass'
          ? CupertinoIcons.clear_circled_solid
          : Icons.clear));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(typed(tester), isEmpty);
      expect(find.text('Невский проспект'), findsNothing);
    });

    testSearch('the field is at the bottom and rises above the keyboard',
        (tester) async {
      expect(tester.getCenter(field).dy, greaterThan(844 / 2));
      if (design == 'glass') {
        expect(tester.getBottomLeft(field).dy,
            lessThan(tester.getTopLeft(find.byType(GlassTabBar)).dy));
      }
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      await enter(tester, 'нев');
      expect(tester.getBottomLeft(field).dy, lessThan(844 - 336));
      expect(tester.getTopLeft(find.text('Невский проспект')).dy,
          lessThan(tester.getTopLeft(field).dy));
    });
  }
}
