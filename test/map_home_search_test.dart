import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/suggest/suggest.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/map_home_search.dart';

class _Account extends AccountCubit {
  void switchUser(String user) => emit(AccountState(session: user));
}

const _mapKey = ValueKey('fixture-map');
const _barKey = ValueKey('map-home-search');
const _cancelKey = ValueKey('search-cancel');
const _filterKey = ValueKey('map-home-filters');
final _input = find.byType(EditableText);
final _results = find.byKey(const ValueKey('map-search-results'));
final _filters = find.byKey(_filterKey);
final _cancel = find.byKey(_cancelKey);

http.Response _json(Object data) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), 200);
http.Response _hits(
  String title, {
  String city = 'msk',
  int id = 42,
  bool street = false,
}) => _json({
  'suggestions': [
    {
      'city_id': city,
      if (city != 'spb') 'feature_id': '$city-osm-way-$id',
      'type': street ? 'street' : 'house',
      'title': title,
      'subtitle': street ? '' : 'Улица Примерная, $id',
      'query': street ? 'Примерная улица, ' : title,
    },
  ],
});

class _Harness {
  final visible = ValueNotifier(true);
  final account = _Account();
  final selected = <HouseData>[];
  late final CityCubit cities;
  int filters = 0;
  int mapTaps = 0;

  Future<void> build(
    WidgetTester tester, {
    bool glass = true,
    bool dark = false,
    String city = 'msk',
    double scale = 1,
    bool remountOnCity = true,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 680);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'location.city': city,
      'location.cities': jsonEncode({
        'cities': [
          City.spb.toJson(),
          for (final id in ['msk', 'samui'])
            {...City.spb.toJson(), 'id': id, 'name': id, 'footprints': true},
        ],
      }),
    });
    cities = CityCubit(await SharedPreferences.getInstance());
    account.switchUser('first');
    addTearDown(cities.close);
    addTearDown(account.close);
    addTearDown(visible.dispose);
    final brightness = dark ? Brightness.dark : Brightness.light;
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: cities),
          BlocProvider<AccountCubit>.value(value: account),
          BlocProvider(create: (_) => AppearanceCubit()),
        ],
        child: MaterialApp(
          theme: glass
              ? glassThemeData(brightness)
              : ThemeData(brightness: brightness),
          home: Scaffold(
            resizeToAvoidBottomInset: false,
            body: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: ValueListenableBuilder(
                  valueListenable: visible,
                  builder: (context, enabled, child) => MapHomeSearch(
                    key: remountOnCity
                        ? ValueKey(context.watch<CityCubit>().state.id)
                        : null,
                    visible: enabled,
                    onFilters: () => filters++,
                    onSelected: selected.add,
                    child: child!,
                  ),
                  child: GestureDetector(
                    key: _mapKey,
                    onTap: () => mapTaps++,
                    behavior: HitTestBehavior.opaque,
                    child: const Center(child: Text('Тестовая карта')),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String id) async {
    await cities.choose(cities.cities.firstWhere((city) => city.id == id));
    await tester.pumpAndSettle();
  }
}

Future<void> _type(WidgetTester tester, String value) async {
  await tester.enterText(_input, value);
  await tester.pump(SuggestCubit.pause);
  await tester.pumpAndSettle();
}

void main() {
  for (final glass in [true, false]) {
    testWidgets(
      'map field preserves map, focus, keyboard and bottom inset, glass=$glass',
      (tester) async {
        final h = _Harness();
        await http.runWithClient(() async {
          await h.build(tester, glass: glass, dark: !glass, scale: 2);
          final map = tester.element(find.byKey(_mapKey));
          final bar = find.byKey(_barKey);
          expect(tester.getBottomLeft(bar), const Offset(16, 648));
          expect(find.text('Адрес или название'), findsOneWidget);
          await tester.tap(_filters);
          await tester.pumpAndSettle();
          expect(h.filters, 1);
          await tester.tap(_input);
          await tester.pumpAndSettle();
          expect(find.text('Недавние'), findsOneWidget);
          expect(_filters, findsNothing);
          expect(_cancel, findsOneWidget);
          tester.view.viewInsets = const FakeViewPadding(bottom: 330);
          await _type(tester, 'Музей');
          expect(tester.getBottomLeft(bar).dy, 340);
          expect(
            tester.getBottomLeft(_results).dy,
            lessThan(tester.getTopLeft(bar).dy),
          );
          expect(tester.element(find.byKey(_mapKey)), same(map));
          await tester.tapAt(const Offset(40, 8));
          await tester.pumpAndSettle();
          expect(h.mapTaps, 0);
          expect(_results, findsNothing);
          await tester.tapAt(const Offset(40, 8));
          expect(h.mapTaps, 1);
          tester.view.resetViewInsets();
          await tester.tap(_input);
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(_results, findsNothing);
          await tester.tap(_input);
          await tester.pumpAndSettle();
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(_results, findsNothing);
          expect(tester.takeException(), isNull);
        }, () => MockClient((request) async => _hits('Музей')));
      },
    );
  }

  testWidgets(
    'exact feature stays on map with city and account scoped recents, no address lookup',
    (tester) async {
      final h = _Harness();
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await h.build(tester);
          await _type(tester, 'муз');
          expect(find.text('На карте'), findsOneWidget);
          await tester.tap(find.text('Музей'));
          await tester.pumpAndSettle();
          expect(h.selected.single.featureId, 'msk-osm-way-42');
          expect(h.selected.single.cityId, 'msk');
          expect(h.selected.single.address, 'Улица Примерная, 42');
          expect(tester.widget<EditableText>(_input).controller.text, 'Музей');
          expect(_results, findsNothing);
          h.visible.value = false;
          await tester.pumpAndSettle();
          expect(_input, findsNothing);
          h.visible.value = true;
          await tester.pumpAndSettle();
          expect(tester.widget<EditableText>(_input).controller.text, 'Музей');
          await tester.tap(find.byIcon(CupertinoIcons.clear_circled_solid));
          await tester.pumpAndSettle();
          final recent = find.byKey(const ValueKey('recent-msk-osm-way-42'));
          expect(recent, findsOneWidget);
          // A press may outlive an edit even if the text returns to the
          // same value before the pointer is released.
          final press = await tester.startGesture(tester.getCenter(recent));
          final editor = tester.widget<EditableText>(_input).controller;
          editor.text = 'Другой';
          editor.clear();
          await press.up();
          await tester.pumpAndSettle();
          expect(h.selected, hasLength(1));
          await tester.tap(recent);
          await tester.pumpAndSettle();
          expect(h.selected.length, 2);
          expect(h.selected.last, same(h.selected.first));
          await h.choose(tester, 'spb');
          await tester.tap(_input);
          await tester.pumpAndSettle();
          expect(recent, findsNothing);
          await h.choose(tester, 'msk');
          await tester.tap(_input);
          await tester.pumpAndSettle();
          expect(recent, findsOneWidget);
          await h.cities.setResearchAccuracy(ResearchAccuracy.strict);
          await tester.pumpAndSettle();
          expect(recent, findsNothing);
          await h.cities.setResearchAccuracy(ResearchAccuracy.balanced);
          await tester.pumpAndSettle();
          expect(recent, findsOneWidget);
          h.account.switchUser('second');
          await tester.pumpAndSettle();
          await tester.tap(_input);
          await tester.pumpAndSettle();
          expect(recent, findsNothing);
          expect(calls.single.url.path, '/v1/suggest');
          expect(calls.single.method, 'GET');
          expect(tester.takeException(), isNull);
        },
        () => MockClient((request) async {
          calls.add(request);
          return _hits('Музей');
        }),
      );
    },
  );

  testWidgets(
    'editing or hiding cancels a pending address lookup, selected legacy house reopens from recents',
    (tester) async {
      final h = _Harness();
      final pending = Completer<http.Response>();
      final calls = <http.Request>[];
      final result = _json({
        'r_name': 'Дом на Невском',
        'r_adress': 'Невский проспект, 1',
        'lat': 59.93,
        'lon': 30.32,
      });
      await http.runWithClient(
        () async {
          await h.build(tester, city: 'spb');
          await _type(tester, 'Невский');
          await tester.tap(find.text('Невский проспект, 1'));
          await tester.pump();
          expect(find.text('Ищем дом…'), findsOneWidget);
          h.visible.value = false;
          await tester.pump();
          pending.complete(result);
          await tester.pumpAndSettle();
          expect(h.selected, isEmpty);
          h.visible.value = true;
          await tester.pumpAndSettle();
          await _type(tester, 'Невский');
          await tester.tap(find.text('Невский проспект, 1'));
          await tester.pumpAndSettle();
          expect(h.selected.single.address, 'Невский проспект, 1');
          await tester.tap(_input);
          await tester.pumpAndSettle();
          expect(find.text('Дом на Невском'), findsOneWidget);
          await tester.tap(find.text('Дом на Невском'));
          await tester.pumpAndSettle();
          expect(h.selected.last.legacyId, h.selected.first.legacyId);
          expect(calls.where((r) => r.url.path == '/v1/house').length, 2);
          expect(calls.every((r) => r.method == 'GET'), isTrue);
          expect(tester.takeException(), isNull);
        },
        () => MockClient((request) async {
          calls.add(request);
          if (request.url.path == '/v1/suggest')
            return _hits('Невский проспект, 1', city: 'spb');
          return pending.future;
        }),
      );
    },
  );

  testWidgets(
    'late suggestion cannot replace current query and unavailable differs from empty',
    (tester) async {
      final h = _Harness();
      final late = Completer<http.Response>();
      var retry = false;
      await http.runWithClient(
        () async {
          await h.build(tester);
          await _type(tester, 'А');
          await tester.pump(const Duration(milliseconds: 250));
          expect(find.text('Загружаю подсказки…'), findsOneWidget);
          await _type(tester, 'Б');
          late.complete(_hits('Старое'));
          await tester.pumpAndSettle();
          expect(find.text('Актуальное'), findsOneWidget);
          expect(find.text('Старое'), findsNothing);
          await _type(tester, 'Сбой');
          expect(find.text('Не удалось получить подсказки.'), findsOneWidget);
          retry = true;
          await tester.tap(find.text('Повторить'));
          await tester.pump(SuggestCubit.pause);
          await tester.pumpAndSettle();
          expect(find.textContaining('Подсказок нет.'), findsOneWidget);
          await tester.tap(_cancel);
          await tester.pumpAndSettle();
          expect(_results, findsNothing);
          expect(h.selected, isEmpty);
          expect(tester.takeException(), isNull);
        },
        () => MockClient((r) async {
          return switch (r.url.queryParameters['q']) {
            'А' => late.future,
            'Сбой' =>
              retry ? _json({'suggestions': []}) : http.Response('', 503),
            _ => _hits('Актуальное'),
          };
        }),
      );
    },
  );
  testWidgets('keyboard submit, bounded recents, drag dismissal, bad address', (
    tester,
  ) async {
    final h = _Harness();
    await http.runWithClient(
      () async {
        await h.build(tester);
        for (var n = 1; n <= 5; n++) {
          await _type(tester, 'Дом $n');
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await tester.pumpAndSettle();
        }
        expect(h.selected.length, 5);
        await tester.tap(_input);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('recent-msk-osm-way-1')),
          findsNothing,
        );
        for (var n = 2; n <= 5; n++) {
          expect(find.byKey(ValueKey('recent-msk-osm-way-$n')), findsOneWidget);
        }
        final handle = tester.getRect(_results).topCenter + const Offset(0, 18);
        await tester.flingFrom(handle, const Offset(0, 75), 900);
        await tester.pumpAndSettle();
        expect(_results, findsNothing);
        await _type(tester, 'Неизвестная 10');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(find.textContaining('Место не найдено.'), findsOneWidget);
        expect(h.selected.length, 5);
        await tester.tap(_cancel);
        await tester.pumpAndSettle();
        expect(_results, findsNothing);
        expect(tester.takeException(), isNull);
      },
      () => MockClient((r) async {
        if (r.url.path != '/v1/suggest') return http.Response('', 404);
        final title = r.url.queryParameters['q']!;
        return title.startsWith('Дом')
            ? _hits(title, id: int.parse(title.split(' ').last))
            : _json({'suggestions': []});
      }),
    );
  });

  testWidgets(
    'a street completes text and a partial search preserves actionable exact rows',
    (tester) async {
      final h = _Harness();
      await http.runWithClient(
        () async {
          await h.build(tester, city: 'samui');
          await h.cities.setHiddenTreasures(true);
          await tester.pumpAndSettle();
          await _type(tester, 'При');
          expect(find.text('Не все источники доступны'), findsOneWidget);
          await tester.tap(find.text('Примерная'));
          await tester.pump(SuggestCubit.pause);
          await tester.pumpAndSettle();
          expect(
            tester.widget<EditableText>(_input).controller.text,
            'Примерная улица, ',
          );
          expect(h.selected, isEmpty);
          await tester.tap(find.text('Дом на острове'));
          await tester.pumpAndSettle();
          expect(h.selected.single.featureId, 'samui-osm-way-42');
          expect(tester.takeException(), isNull);
        },
        () => MockClient((r) async {
          if (r.url.path != '/v1/suggest') return http.Response('', 503);
          final street = r.url.queryParameters['q'] == 'При';
          return _hits(
            street ? 'Примерная' : 'Дом на острове',
            city: 'samui',
            street: street,
          );
        }),
      );
    },
  );
  for (final rebuildFirst in [false, true]) {
    testWidgets(
      'city changes while exact lookup is pending, rebuild first=$rebuildFirst',
      (tester) async {
        final h = _Harness();
        final pending = Completer<http.Response>();
        var submitted = false;
        await http.runWithClient(
          () async {
            await h.build(tester, city: 'spb', remountOnCity: false);
            await tester.enterText(_input, 'Невский, 1');
            await tester.testTextInput.receiveAction(TextInputAction.search);
            await tester.pump();
            expect(submitted, isTrue);
            await h.cities.choose(
              h.cities.cities.firstWhere((c) => c.id == 'msk'),
            );
            if (rebuildFirst) await tester.pump();
            pending.complete(
              _json({
                'r_name': 'Старый результат',
                'r_adress': 'Невский, 1',
                'lat': 59.93,
                'lon': 30.32,
              }),
            );
            // The HTTP reply may arrive in the gap between city selection
            // and the framework rebuilding the map.
            await tester.idle();
            await tester.pumpAndSettle();
            expect(h.selected, isEmpty);
            expect(
              tester.widget<EditableText>(_input).controller.text,
              isEmpty,
            );
            expect(_results, findsNothing);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            expect(r.url.path, '/v1/house');
            submitted = true;
            return pending.future;
          }),
        );
      },
    );
  }
  testWidgets(
    'keyboard can reach a specific result without a pointer or a page transition',
    (tester) async {
      final h = _Harness();
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await http.runWithClient(
        () async {
          await h.build(tester);
          await _type(tester, 'Дом');
          final row = find.byKey(const ValueKey('suggestion-msk-osm-way-2'));
          expect(row, findsOneWidget);
          bool focused() {
            final node = FocusManager.instance.primaryFocus?.context;
            if (node == null) return false;
            final element = tester.element(row);
            var match = identical(node, element);
            node.visitAncestorElements((parent) {
              match = identical(parent, element);
              return !match;
            });
            return match;
          }

          for (var n = 0; n < 9 && !focused(); n++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pumpAndSettle();
          }
          expect(focused(), isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(h.selected.single.featureId, 'msk-osm-way-2');
          expect(_results, findsNothing);
          expect(tester.takeException(), isNull);
        },
        () => MockClient(
          (r) async => _json({
            'suggestions': [
              for (var n = 1; n <= 2; n++)
                {
                  'city_id': 'msk',
                  'feature_id': 'msk-osm-way-$n',
                  'type': 'house',
                  'title': 'Дом $n',
                  'subtitle': 'Улица Примерная, $n',
                  'query': 'Дом $n',
                },
            ],
          }),
        ),
      );
    },
  );
}
