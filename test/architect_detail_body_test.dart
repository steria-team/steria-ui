import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/architect_detail_body.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';

http.Response _json(Object value) => http.Response.bytes(
  utf8.encode(json.encode(value)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
const _bio = {
  'full_name': 'Огюст Монферран',
  'years': '1786–1858',
  'text': 'Архитектор родом из Франции.',
  'sources': ['https://a.example/bio'],
};
const _work = {
  'r_name': 'Единственная работа',
  'r_adress': 'Улица, дом 1',
  'r_architect': 'Монферран О.',
  'r_years_string': '1858',
  'lat': 59.9,
  'lon': 30.3,
};

Future<void> _mount(
  WidgetTester tester, {
  String city = 'spb',
  String name = 'Монферран О.',
  bool glass = true,
  Brightness brightness = Brightness.light,
  double width = 390,
  double scale = 1,
  ScrollController? scroll,
  ValueChanged<HouseData>? choose,
  ValueNotifier<bool>? readGate,
  GlobalKey<NavigatorState>? navigatorKey,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final account = AccountCubit();
  final cities = CityCubit();
  addTearDown(account.close);
  addTearDown(cities.close);
  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider.value(value: account),
        BlocProvider.value(value: cities),
      ],
      child: MaterialApp(
        navigatorKey: navigatorKey,
        theme: glass
            ? glassThemeData(brightness)
            : ThemeData(brightness: brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: ArchitectDetailBody(
            architect: name,
            city: city,
            scrollController: scroll,
            readGate: readGate,
            onChoose: choose ?? (_) {},
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final glass in [true, false]) {
    testWidgets(
      '${glass ? 'glass' : 'classic'} keeps biography with a single work and exact callback',
      (tester) async {
        final requests = <http.Request>[];
        HouseData? selected;
        await http.runWithClient(
          () async {
            await _mount(
              tester,
              glass: glass,
              choose: (work) => selected = work,
            );
            await tester.pumpAndSettle();
            expect(find.text('Огюст Монферран'), findsOneWidget);
            expect(find.text('Монферран О.'), findsNothing);
            expect(find.text('1786–1858'), findsOneWidget);
            expect(find.text(_bio['text']! as String), findsOneWidget);
            expect(find.text('Зданий в базе: 1'), findsOneWidget);
            expect(find.byType(HouseThumbnail), findsOneWidget);
            await tester.tap(find.text('Источники'));
            await tester.pumpAndSettle();
            expect(find.text('a.example'), findsOneWidget);
            Navigator.of(tester.element(find.text('a.example'))).pop();
            await tester.pumpAndSettle();
            await tester.ensureVisible(find.text('Единственная работа'));
            await tester.tap(find.text('Единственная работа'));
            expect(selected?.name, _work['r_name']);
            expect(selected?.cityId, 'spb');
            expect(selected?.legacyId, isNotNull);
            expect(
              requests.where((r) => r.url.path.contains('biography')),
              hasLength(1),
            );
            expect(requests.every((r) => r.method == 'GET'), isTrue);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            requests.add(r);
            return r.url.path.endsWith('biography')
                ? _json(_bio)
                : _json({
                    'works': [_work],
                  });
          }),
        );
      },
    );
  }

  testWidgets(
    'works load independently, retry only works, and show an honest empty state',
    (tester) async {
      final pending = Completer<http.Response>();
      final requests = <http.Request>[];
      await http.runWithClient(
        () async {
          await _mount(tester);
          await tester.pump(const Duration(milliseconds: 20));
          expect(find.text('Огюст Монферран'), findsOneWidget);
          expect(find.text('Загружаем работы'), findsOneWidget);
          pending.complete(http.Response('', 500));
          await tester.pumpAndSettle();
          expect(find.text('Архитектор родом из Франции.'), findsOneWidget);
          await tester.tap(find.text('Не удалось загрузить работы. Повторить'));
          await tester.pumpAndSettle();
          expect(find.text('Других работ в базе пока нет'), findsOneWidget);
          expect(
            requests.where((r) => r.url.path.endsWith('biography')),
            hasLength(1),
          );
          expect(requests.every((r) => r.method == 'GET'), isTrue);
        },
        () => MockClient((r) async {
          requests.add(r);
          if (r.url.path.endsWith('biography')) return _json(_bio);
          return requests.where((r) => r.url.path == '/v1/architect').length ==
                  1
              ? pending.future
              : _json({'works': []});
        }),
      );
    },
  );

  testWidgets(
    'outside Petersburg keeps exact source attribution and never requests biography',
    (tester) async {
      const credit = 'А. Иванов; Б. Петров, бюро';
      final requests = <http.Request>[];
      HouseData? selected;
      await http.runWithClient(
        () async {
          await _mount(
            tester,
            city: 'msk',
            name: credit,
            choose: (work) => selected = work,
          );
          await tester.pumpAndSettle();
          expect(find.text(credit), findsOneWidget);
          expect(
            find.textContaining('Личность и биография не подтверждены'),
            findsOneWidget,
          );
          expect(find.text('Зданий с таким указанием: 1'), findsOneWidget);
          expect(find.text('Чужой город'), findsNothing);
          await tester.ensureVisible(find.text('Точная работа'));
          await tester.tap(find.text('Точная работа'));
          expect(selected?.featureId, 'msk-osm-way-42');
          expect(selected?.cityId, 'msk');
          expect(requests, hasLength(1));
          expect(requests.single.url.queryParameters, {
            'name': credit,
            'city': 'msk',
          });
          expect(requests.single.method, 'GET');
        },
        () => MockClient((r) async {
          requests.add(r);
          return _json({
            'identity_status': 'unresolved_source_label',
            'biography_status': 'unavailable',
            'attribution': 'source_reported_labels',
            'works': [
              {
                'city_id': 'msk',
                'feature_id': 'msk-osm-way-42',
                'r_name': 'Точная работа',
                'r_adress': 'Москва, Улица, 1',
                'r_architect': credit,
              },
              {
                'city_id': 'spb',
                'feature_id': 'spb-osm-way-43',
                'r_name': 'Чужой город',
                'r_adress': 'Улица, 2',
                'r_architect': credit,
              },
            ],
          });
        }),
      );
    },
  );

  testWidgets(
    'pending biography reads pause with a hidden or unsettled step and resume by GET',
    (tester) async {
      final gate = ValueNotifier(false);
      final navigator = GlobalKey<NavigatorState>();
      addTearDown(gate.dispose);
      final requests = <http.Request>[];
      var biographyReads = 0;
      await http.runWithClient(
        () async {
          await _mount(tester, readGate: gate, navigatorKey: navigator);
          await tester.pump(const Duration(milliseconds: 50));
          expect(biographyReads, 0);
          gate.value = true;
          await tester.pump(const Duration(milliseconds: 50));
          expect(biographyReads, 1);
          gate.value = false;
          await tester.pump(const Duration(seconds: 10));
          expect(biographyReads, 1);
          gate.value = true;
          await tester.pump(const Duration(milliseconds: 50));
          expect(biographyReads, 2);
          navigator.currentState!.push(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('Другой шаг')),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pump(const Duration(seconds: 10));
          expect(biographyReads, 2);
          navigator.currentState!.pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pumpAndSettle();
          expect(biographyReads, 3);
          expect(find.text('Архитектор родом из Франции.'), findsOneWidget);
          expect(requests.every((r) => r.method == 'GET'), isTrue);
          await tester.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((r) async {
          requests.add(r);
          if (!r.url.path.endsWith('biography')) return _json({'works': []});
          biographyReads++;
          return biographyReads < 3 ? http.Response('', 202) : _json(_bio);
        }),
      );
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets(
      '320px enlarged text ${brightness.name} expands biography and scrolls without overflow',
      (tester) async {
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        final longText = List.filled(
          10,
          'Достоверное описание проектов архитектора.',
        ).join(' ');
        await http.runWithClient(
          () async {
            await _mount(
              tester,
              width: 320,
              scale: 1.5,
              brightness: brightness,
              scroll: scroll,
            );
            await tester.pumpAndSettle();
            expect(find.text('Читать полностью'), findsOneWidget);
            await tester.ensureVisible(find.text('Читать полностью'));
            await tester.tap(find.text('Читать полностью'));
            await tester.pumpAndSettle();
            expect(tester.widget<Text>(find.text(longText)).maxLines, isNull);
            await tester.scrollUntilVisible(
              find.text('Единственная работа'),
              200,
            );
            expect(scroll.offset, greaterThan(0));
            expect(
              find.text('Единственная работа').hitTestable(),
              findsOneWidget,
            );
            expect(tester.takeException(), isNull);
          },
          () => MockClient(
            (r) async => r.url.path.endsWith('biography')
                ? _json({
                    ..._bio,
                    'full_name': 'Архитектор с очень длинным составным именем',
                    'text': longText,
                  })
                : _json({
                    'works': [_work],
                  }),
          ),
        );
      },
    );
  }
}
