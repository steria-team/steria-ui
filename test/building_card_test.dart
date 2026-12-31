import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_house_detail_row.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/classic_house_detail_row.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';
import 'package:steriaf/ui/widgets/house_picture_switch.dart';

import 'approximate_illustration_test.dart' as approximate;
import 'building_facts_test.dart' as building;
import 'city_photo_parity_test.dart' as photo;
import 'draw_building.dart';
import 'launch.dart';
import 'metropolises_test.dart' as fixture;

const _cities = ['spb', 'samui', 'msk', 'bangkok'];

/// The same building in every city: whatever differs is made by the page.
Map<String, dynamic> _facts() => {
  'name': building.fact('Дом', 'source_reported'),
  'address': building.fact('Новая улица, 1', 'map_derived'),
  'purpose': building.fact('Школа', 'ai_found'),
  'original_purpose': {'confidence': 'unknown'},
  'years': {
    'confidence': 'conflict',
    'conflict': true,
    'sources': [
      building.claim('1900', 'verified'),
      building.claim('1910', 'verified'),
    ],
  },
  'architect': {'confidence': 'unknown'},
  'style': {'confidence': 'unknown'},
};

Map<String, dynamic> _raw(String city) => {
  if (city != 'spb') ...photo.house(city),
  'city_id': city,
  'r_name': 'Дом',
  'r_adress': 'Новая улица, 1',
  'r_architect': '',
  'r_years_string': '',
  'r_style': '',
  'purpose': {'now': 'Школа'},
  'building_facts': _facts(),
  'illustration': null,
  'illustration_beta': null,
};

/// What the card says, from top to bottom.
Future<List<String>> _card(
  WidgetTester tester,
  String city,
  String design,
) async {
  SharedPreferences.setMockInitialValues({
    'appearance.design': design,
    'appearance.animations': false,
    'location.city': city,
    'location.cities': json.encode(photo.catalog()),
  });
  final card = <String>[];
  final posts = <http.Request>[];
  await http.runWithClient(
    () async {
      await launch(tester, width: 390, loadCities: city != 'spb');
      if (city == 'spb') {
        final house = HouseData.fromJson(_raw(city), cityId: city);
        final context = tester.element(find.byType(Scaffold).first);
        if (design == 'glass') {
          GlassHousePage.open(context, house);
        } else {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => HousePage(houseData: house)),
          );
        }
      } else {
        await tester.tap(find.text('Дом').first);
      }
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('unknown-building-disclosure')),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final facts = find.byType(BuildingCardFacts);
      List<String> rows() => [
        for (final widget in tester.widgetList(
          find.descendant(
            of: facts,
            matching: find.byWidgetPredicate(
              (w) => w is GlassHouseDetailRow || w is ClassicHouseDetailRow,
            ),
          ),
        ))
          switch (widget) {
            GlassHouseDetailRow(:final title) => title,
            // The old design puts a colon after the title.
            ClassicHouseDetailRow(:final title) => title.replaceFirst(':', ''),
            _ => '',
          },
      ];
      card.addAll(rows());
      final actions = find.byKey(const ValueKey('building-card-after-primary'));
      final actionTexts = find.descendant(of: actions, matching: find.byType(Text)).evaluate().toSet();
      card.addAll([
        for (final element in find.descendant(of: facts, matching: find.byType(Text)).evaluate())
          if (!actionTexts.contains(element))
            if ((element.widget as Text).data case final data?) data,
      ]);
      final fold = find.byKey(const ValueKey('unknown-building-disclosure'));
      await tester.ensureVisible(fold);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: fold, matching: find.byType(Text)).first,
      );
      await tester.pumpAndSettle();
      card.add('открыто: ${rows().join(', ')}');
      expect(tester.takeException(), isNull);
      expect(posts, isEmpty);
    },
    () => MockClient((r) async {
      if (r.method != 'GET') posts.add(r);
      if (r.url.path == '/v1/cities') {
        return fixture.jsonResponse(photo.catalog());
      }
      if (r.url.path == '/v1/city/houses') {
        return fixture.jsonResponse({
          'houses': [_raw(city)],
          'total': 1,
        });
      }
      if (r.url.path == '/v1/feature/${fixture.id(city)}') {
        return fixture.jsonResponse({
          ...fixture.detail(city),
          'info': <String, dynamic>{},
          'house': _raw(city),
          'building_facts': _facts(),
        });
      }
      return http.Response('', 404);
    }),
  );
  return card;
}

void main() {
  for (final design in ['glass', 'classic']) {
    testWidgets('$design: the card is the same in every city', (tester) async {
      final reference = await _card(tester, 'spb', design);
      expect(reference.take(3), ['Год постройки', 'Адрес', 'Назначение']);
      expect(
        reference,
        contains('Пока не знаем: стиль, первоначальное назначение, архитектор'),
      );
      // Once for all the fields, while the AI and the conflict keep words.
      expect(
        reference.where((t) => t.startsWith('Сведения из открытых')),
        hasLength(1),
      );
      expect(reference, isNot(contains('Источник · не проверено')));
      expect(reference.any((t) => t.contains('Найдено ИИ')), isTrue);
      expect(reference.any((t) => t.contains('Разночтения')), isTrue);
      expect(
        reference.last,
        'открыто: Год постройки, Адрес, Назначение, '
        'Стиль, Первоначальное назначение, Архитекторы',
      );
      for (final city in _cities.skip(1)) {
        expect(await _card(tester, city, design), reference, reason: city);
      }
    });
  }

  testWidgets('A compact badge keeps the full label for a screen reader', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FactAccuracyBadge(
            field: 'Адрес',
            fact: BuildingFact.fromJson(
              building.fact('Новая улица, 1', 'source_reported'),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Источник · не проверено'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('Источник · не проверено')),
      findsOneWidget,
    );
    expect(
      tester.getSize(find.byType(FactAccuracyBadge)).shortestSide,
      greaterThanOrEqualTo(44),
    );
    semantics.dispose();
  });

  for (final glass in [true, false]) {
    for (final width in [320.0, 390.0]) {
      testWidgets('The switch keeps to its words, glass=$glass, $width', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          BlocProvider(
            create: (_) => AppearanceCubit(),
            child: MaterialApp(
              theme: glass ? glassThemeData(Brightness.light) : ThemeData(),
              home: Scaffold(
                body: Center(
                  child: HousePictureSwitch(
                    choices: const [
                      PictureChoice.photo,
                      PictureChoice.classic,
                      PictureChoice.beta,
                    ],
                    selected: PictureChoice.photo,
                    onChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        final segments = [
          for (final name in ['photo', 'classic', 'beta'])
            tester.getRect(find.byKey(ValueKey('picture-choice-$name'))),
        ];
        // It used to take three whole lines and cover the heading.
        expect(segments.map((r) => r.top).toSet(), hasLength(1));
        expect(segments.every((r) => r.width < width / 2), isTrue);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('Without a photo one button; only a kind starts a drawing', (
    tester,
  ) async {
    final requests = <http.Request>[];
    await http.runWithClient(
      () async {
        await approximate.mount(
          tester,
          HouseData.fromJson(approximate.fixture('spb')),
          glass: true,
        );
        await tester.pumpAndSettle();
        expect(drawBuilding, findsOneWidget);
        expect(find.byType(HousePictureSwitch), findsNothing);
        await tester.tap(drawBuilding);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('draw-approximate')), findsOneWidget);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('draw-approximate')), findsNothing);
        expect(drawBuilding, findsOneWidget);
        expect(requests.where((r) => r.method != 'GET'), isEmpty);
        await pickDrawing(tester, 'approximate');
        await tester.pumpAndSettle();
        final posts = requests.where((r) => r.method == 'POST');
        expect(posts, hasLength(1));
        expect(posts.single.url.path, endsWith('/approximate'));
        expect(tester.takeException(), isNull);
      },
      () => MockClient((r) async {
        requests.add(r);
        return r.method == 'POST'
            ? http.Response('{"error":"quota"}', 429)
            : http.Response('', 204);
      }),
    );
  });
}
