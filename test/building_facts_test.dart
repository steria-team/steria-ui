import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';
import 'package:steriaf/ui/widgets/house_purpose.dart';
import 'package:steriaf/ui/widgets/classic_house_detail_row.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/data/featured_houses.dart';

import 'launch.dart';
import 'metropolises_test.dart' as fixture;
import 'city_photo_parity_test.dart' as photo;

Map<String, dynamic> claim(
  String value,
  String confidence, {
  String url = 'https://example.org/archive',
}) => {
  'value': value,
  'confidence': confidence,
  'verified': confidence == 'verified',
  'checked_at': '2026-12-30T13:00:00Z',
  'source': {
    'url': url,
    'title': 'Архивный источник',
    'match': 'exact_address_geometry',
  },
};
Map<String, dynamic> fact(
  String value,
  String confidence, {
  bool conflict = false,
}) => {
  'value': value,
  'confidence': confidence,
  'conflict': conflict,
  'checked_at': '2026-12-30T13:00:00Z',
  'sources': [claim(value, confidence)],
};
Map<String, dynamic> facts(String city) => {
  'name': fact('Каноническое здание $city', 'source_reported'),
  'address': fact('Новая улица, 1', 'map_derived'),
  'purpose': fact('Исследованное назначение', 'ai_found'),
  'original_purpose': {
    ...fact('Историческое назначение', 'verified', conflict: true),
    'sources': [
      claim('Историческое назначение', 'verified'),
      claim('Другое назначение', 'ai_found'),
    ],
  },
  'years': {
    'value': '1900',
    'confidence': 'conflict',
    'conflict': true,
    'sources': [claim('1900', 'verified'), claim('1910', 'verified')],
  },
  'architect': fact('Точное имя архитектора', 'source_reported'),
  'style': {'confidence': 'unknown'},
  'site': fact('Чужой отель', 'verified'),
};

Map<String, dynamic> raw(String city) => {
  if (city != 'spb') ...photo.house(city),
  'city_id': city,
  'r_name': 'A',
  'r_adress': 'Старый адрес',
  'r_architect': 'Старый автор',
  'r_years_string': '1890',
  'r_style': 'Старый стиль',
  'purpose': {'now': 'Старое назначение', 'was': 'Старое первоначальное'},
  'building_facts': facts(city),
};

void main() {
  test(
    'canonical facts win, unknown/conflict never resurrect stale values',
    () {
      for (final city in ['spb', 'samui', 'msk', 'bangkok']) {
        final house = HouseData.fromJson(raw(city), cityId: city);
        expect(house.name, 'Каноническое здание $city');
        expect(house.address, 'Новая улица, 1');
        expect(house.architect, 'Точное имя архитектора');
        expect(house.purpose?.now, 'Исследованное назначение');
        expect(house.purpose?.was, 'Историческое назначение');
        expect(house.year, '');
        expect(house.style, '');
        expect(
          house.accuracy('year')?.displayConfidence,
          BuildingFactConfidence.conflict,
        );
        expect(
          house.accuracy('purpose')?.displayConfidence,
          BuildingFactConfidence.aiFound,
        );
        expect(house.accuracy('original_purpose')?.sources, hasLength(2));
        expect(house.buildingFacts.containsKey('site'), isFalse);
        expect(house.hasAiFound, isTrue);
      }
    },
  );

  test('public site never becomes header, identity is city and feature ID', () {
    final seed = HouseData(
      name: 'A',
      address: '',
      cityId: 'samui',
      featureId: fixture.id('samui'),
    );
    final data = FeatureDetail({
      'city': 'samui',
      'id': seed.featureId,
      'house': {
        ...raw('samui'),
        'building_facts': {
          'name': {'confidence': 'unknown'},
        },
      },
      'building_facts': {
        'name': {'confidence': 'unknown'},
        'address': {'confidence': 'unknown'},
      },
      'site_info': {'name': fact('Публичный отель', 'verified')},
    }).displayHouse(seed);
    expect(data.name, 'Здание');
    expect(data.address, isEmpty);
    expect(data.buildingFacts.containsKey('site'), isFalse);
    final wrong = FeatureDetail({
      'city': 'msk',
      'id': seed.featureId,
      'building_facts': facts('msk'),
    });
    expect(wrong.displayHouse(seed), same(seed));
    expect(
      HouseData.fromJson(raw('samui'), cityId: 'bangkok').hasCanonicalFacts,
      isFalse,
    );
  });

  test(
    'old server values retain the old model; unexpected confidence is unknown',
    () {
      final legacy = HouseData.fromJson({
        'r_name': 'Old name',
        'r_adress': 'Old address',
      });
      expect(legacy.name, 'Old name');
      expect(legacy.accuracy('name'), isNull);
      final parsed = BuildingFact.fromJson({
        'value': 'speculation',
        'confidence': 'unsupported',
        'sources': [claim('value', 'ai_found', url: 'javascript:alert(1)')],
      });
      expect(parsed.value, isNull);
      expect(parsed.displayConfidence, BuildingFactConfidence.unknown);
      expect(parsed.sources.single.url, isNull);
      final purpose = HousePurpose.fromJson({
        'now': 'Old use',
        'building_facts': facts('spb'),
      });
      expect(purpose.now, 'Исследованное назначение');
      expect(
        purpose.accuracy('purpose')?.displayConfidence,
        BuildingFactConfidence.aiFound,
      );
    },
  );

  for (final city in ['spb', 'samui', 'msk', 'bangkok']) {
    for (final design in ['glass', 'classic']) {
      testWidgets(
        '$city $design: ordinary card shows canonical confidence with compact source sheet',
        (tester) async {
          SharedPreferences.setMockInitialValues({
            'appearance.design': design,
            'appearance.animations': false,
            'appearance.themeMode': (city == 'spb' || city == 'bangkok')
                ? 'dark'
                : 'light',
            'location.city': city,
            'location.cities': json.encode(photo.catalog()),
          });
          final calls = <http.Request>[];
          Future<void> reveal(Finder target) async {
            if (target.evaluate().isEmpty) {
              await tester.scrollUntilVisible(
                target,
                150,
                scrollable: find.byType(Scrollable).first,
                maxScrolls: 60,
              );
            }
            await tester.ensureVisible(target.first);
            await tester.pumpAndSettle();
          }

          await http.runWithClient(
            () async {
              await launch(
                tester,
                width: design == 'glass' ? 320 : 390,
                loadCities: city != 'spb',
              );
              if (city == 'spb') {
                final house = HouseData.fromJson(raw(city), cityId: city);
                final context = tester.element(find.byType(Scaffold).first);
                if (design == 'glass') {
                  GlassHousePage.open(context, house);
                } else {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => HousePage(houseData: house),
                    ),
                  );
                }
              } else {
                await tester.tap(find.text('Parity $city').first);
              }
              await tester.pumpAndSettle();
              final card = find.byType(
                design == 'glass' ? GlassHousePage : HousePage,
              );
              expect(card, findsOneWidget);
              final badge = find.byWidgetPredicate(
                (w) => w is FactAccuracyBadge && w.field == 'Назначение',
              );
              await reveal(badge);
              expect(find.text('Исследованное назначение'), findsOneWidget);
              expect(
                tester.widget<FactAccuracyBadge>(badge).fact.displayConfidence,
                BuildingFactConfidence.aiFound,
              );
              expect(find.textContaining('Старое назначение'), findsNothing);
              await tester.tap(badge);
              await tester.pumpAndSettle();
              expect(
                find.text('Область: здание, не организация внутри него.'),
                findsOneWidget,
              );
              expect(find.text('Дата проверки: 30.12.2026'), findsOneWidget);
              expect(find.text('Архивный источник'), findsOneWidget);
              final close = find.text('Закрыть').last;
              await tester.ensureVisible(close);
              await tester.tap(close);
              await tester.pumpAndSettle();
              final conflicted = find.byWidgetPredicate(
                (w) =>
                    w is FactAccuracyBadge &&
                    w.field == 'Первоначальное назначение',
              );
              await reveal(conflicted);
              expect(
                tester
                    .widget<FactAccuracyBadge>(conflicted)
                    .fact
                    .displayConfidence,
                BuildingFactConfidence.conflict,
              );
              await tester.tap(conflicted);
              await tester.pumpAndSettle();
              // Both alternatives are in the evidence sheet, not silently merged.
              expect(find.text('Другое назначение'), findsOneWidget);
              Navigator.of(tester.element(find.text('Другое назначение')))
                  .pop();
              await tester.pumpAndSettle();
              final year = find.byWidgetPredicate(
                (w) => w is FactAccuracyBadge && w.field == 'Год постройки',
              );
              await reveal(year);
              expect(tester.widget<FactAccuracyBadge>(year).fact.value, isNull);
              expect(find.text('1890'), findsNothing);
              expect(calls.where((r) => r.method == 'POST'), isEmpty);
              expect(tester.takeException(), isNull);
            },
            () => MockClient((r) async {
              calls.add(r);
              final path = r.url.path;
              if (path == '/v1/cities')
                return fixture.jsonResponse(photo.catalog());
              if (path == '/v1/city/houses')
                return fixture.jsonResponse({
                  'houses': [photo.house(city)],
                  'total': 1,
                });
              if (path == '/v1/feature/${fixture.id(city)}')
                return fixture.jsonResponse({
                  ...fixture.detail(city),
                  'house': raw(city),
                  'building_facts': facts(city),
                  'site_info': {'name': fact('Чужой отель', 'verified')},
                });
              return http.Response('', 404);
            }),
          );
        },
      );
    }
  }
  test('Bundled Petersburg image cannot replace live shared facts', () {
    final fixture = featuredHouses.first;
    final house = HouseData.fromJson({
      ...raw('spb'),
      'lat': fixture.lat,
      'lon': fixture.lon,
    });
    final pictured = withPhoto(house);
    expect(pictured.name, house.name);
    expect(pictured.year, isEmpty);
    expect(pictured.purpose?.now, house.purpose?.now);
    expect(
      pictured.accuracy('years')?.displayConfidence,
      BuildingFactConfidence.conflict,
    );
    expect(pictured.photo, fixture.photo);
    expect(pictured.purposeUrl, isNull);
  });

  testWidgets(
    'SPB live purpose response replaces both standard rows without a new POST',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final calls = <http.Request>[];
      var finished = false;
      final account = await AccountCubit.load();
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
                  body: ListView(
                    children: [
                      HousePurposeView(
                        house: HouseData.fromJson({
                          ...raw('spb'),
                          'purpose_url': '/v1/purpose/fact-fixture',
                          'building_facts': {
                            'purpose': {'confidence': 'unknown'},
                            'original_purpose': {'confidence': 'unknown'},
                          },
                        }),
                        style: const TextStyle(),
                        noteStyle: const TextStyle(),
                        accent: Colors.black,
                        row: (content) => content,
                        canonicalRow: (field, content, accuracy) =>
                            ClassicHouseDetailRow(
                              title: field == 'purpose'
                                  ? 'Назначение'
                                  : 'Первоначальное назначение',
                              value: accuracy.value ?? 'Пока неизвестно',
                              content: content,
                              accuracy: accuracy,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          await tester.pump();
          expect(find.byType(ResearchDesk), findsOneWidget);
          finished = true;
          await tester.pump(const Duration(seconds: 3));
          await tester.pumpAndSettle();
          expect(find.byType(ResearchDesk), findsNothing);
          expect(find.text('Исследованное назначение'), findsOneWidget);
          expect(find.text('Историческое назначение'), findsOneWidget);
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
          expect(
            calls.where((r) => r.url.path == '/v1/purpose/fact-fixture'),
            hasLength(2),
          );
          await tester.pumpWidget(const SizedBox());
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == '/v1/purpose/fact-fixture') {
            if (!finished) return http.Response('', 202);
            return fixture.jsonResponse({
              'now': 'stale',
              'building_facts': facts('spb'),
            });
          }
          return http.Response('', 404);
        }),
      );
      await account.close();
    },
  );
  testWidgets(
    'Small dark glass evidence badge has semantic status, keyboard activation and drag close',
    (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final semantics = tester.ensureSemantics();

      final evidence = BuildingFact.fromJson(fact('Архив', 'source_reported'));
      await tester.pumpWidget(
        BlocProvider(
          create: (_) => AppearanceCubit(),
          child: MaterialApp(
            theme: glassThemeData(Brightness.dark),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: Scaffold(
              body: Center(
                child: FactAccuracyBadge(field: 'Назначение', fact: evidence),
              ),
            ),
          ),
        ),
      );
      expect(
        find.bySemanticsLabel(RegExp('Назначение: Источник · не проверено')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        find.text('Область: здание, не организация внутри него.'),
        findsOneWidget,
      );
      final heading = find.text('Назначение');
      await tester.dragFrom(
        tester.getTopLeft(heading) + const Offset(10, -25),
        const Offset(0, 280),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Область: здание, не организация внутри него.'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );
}
