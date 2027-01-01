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
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';
import 'package:steriaf/ui/widgets/building_reliability.dart';
import 'package:steriaf/ui/widgets/classic_house_detail_row.dart';
import 'package:steriaf/ui/glass/glass_house_detail_row.dart';
import 'package:steriaf/ui/widgets/copy_address.dart';
import 'package:steriaf/ui/widgets/building_data_disclosure.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/data/featured_houses.dart';

import 'launch.dart';
import 'metropolises_test.dart' as fixture;
import 'city_photo_parity_test.dart' as photo;

import 'purpose_view.dart';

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

  test('floors and series are shown only when a register knows them', () {
    final plain = HouseData.fromJson(raw('msk'), cityId: 'msk');
    List<String> shown(HouseData house) =>
        buildingCardFacts(house, house.purpose).map((f) => f.field).toList();
    expect(shown(plain), isNot(contains('floors')));
    expect(shown(plain), isNot(contains('series')));
    final house = HouseData.fromJson({
      ...raw('msk'),
      'building_facts': {
        ...facts('msk'),
        'floors': fact('5–9', 'source_reported'),
        'series': fact('П-44', 'source_reported'),
      },
    }, cityId: 'msk');
    expect(shown(house).take(3), ['years', 'floors', 'series']);
    final floors = buildingCardFacts(house, house.purpose)[1];
    expect((floors.title, floors.value), ('Этажей', '5–9'));
    expect(floors.accuracy!.sources, isNotEmpty);
  });

  test('the opening of a shopping centre is a line of its own, not the year', () {
    HouseData house(Map<String, dynamic> opened) => HouseData.fromJson({
      ...raw('msk'),
      'building_facts': {...facts('msk')..remove('years'), 'opened': opened},
    }, cityId: 'msk');
    final one = buildingCardFacts(house(fact('2006', 'source_reported')), null);
    final line = one.singleWhere((f) => f.field == 'opened');
    expect((line.title, line.value, line.known), ('Торговый центр открыт', '2006', true));
    expect(primaryYearText(one.singleWhere((f) => f.field == 'years')), isEmpty);
    final two = buildingCardFacts(house({
      'confidence': 'conflict', 'conflict': true,
      'sources': [
        claim('2006', 'source_reported'),
        claim('2007', 'source_reported', url: 'https://example.org/second'),
      ],
    }), null).singleWhere((f) => f.field == 'opened');
    expect((two.value, two.known), ('2006 или 2007', true));
    expect(buildingCardFacts(HouseData.fromJson(raw('msk'), cityId: 'msk'), null)
        .map((f) => f.field), isNot(contains('opened')));
  });

  test('address-only preview retains exact identity and updated address in legacy detail', () {
    final id = fixture.id('msk');
    final seed = HouseData(name: 'Старый адрес, 1', address: 'Старый адрес, 1',
      cityId: 'msk', featureId: id);
    final detail = FeatureDetail({
      'city': 'msk', 'id': id, 'address': 'Новый адрес, 1',
    });
    final house = detail.displayHouse(seed);
    expect(house.name, 'Новый адрес, 1');
    expect(house.address, 'Новый адрес, 1');
    expect(house.featureId, id);
    expect(house.fact('name'), isNull);
    expect(mapBuildingTitle(' Дом ', 'Адрес'), 'Дом');
    expect(mapBuildingTitle('  ', 'Адрес'), 'Адрес');
    expect(mapBuildingTitle('', ' '), 'Здание без названия');
    expect(buildingReliabilityFields(house, []).first.fact.value, isNull);
    final actualName = HouseData.fromJson({
      ...raw('msk'),
      'building_facts': {
        'name': fact('Новая улица, 1', 'verified'),
        'address': fact('Новая улица, 1', 'map_derived'),
      },
    }, cityId: 'msk');
    expect(actualName.name, actualName.address);
    expect(buildingReliabilityFields(actualName, []).first.fact.value,
      'Новая улица, 1');
    expect(buildingReliabilityFields(actualName, []).first.fact.displayConfidence,
      BuildingFactConfidence.verified);
    final legacyNamed = HouseData(name: 'Дом 1', address: 'Дом 1',
      researchFacts: {'name': ResearchFact(aiFound: false,
        sourceReported: true, source: Uri.parse('https://example.org/archive'),
        value: 'Дом 1')});
    expect(buildingReliabilityFields(legacyNamed, []).first.fact.value, 'Дом 1');

  });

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
          Future<void> reveal(Finder target, {double delta = 150}) async {
            if (target.evaluate().isEmpty) {
              await tester.scrollUntilVisible(
                target,
                delta,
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
              final summary = find.byType(BuildingReliabilitySummary);
              await reveal(summary);
              expect(summary, findsOneWidget);
              expect(find.byType(FactAccuracyBadge), findsNothing);
              final fields = tester.widget<BuildingReliabilitySummary>(summary).fields;
              expect(find.text('Исследованное назначение'), findsOneWidget);
              expect(fields.singleWhere((f) => f.field == 'purpose').fact
                  .displayConfidence, BuildingFactConfidence.aiFound);
              expect(fields.singleWhere((f) => f.field == 'original_purpose').fact
                  .displayConfidence, BuildingFactConfidence.conflict);
              expect(fields.singleWhere((f) => f.field == 'years').fact.value, isNull);
              expect(find.textContaining('Старое назначение'), findsNothing);
              await tester.tap(find.byKey(const ValueKey('building-reliability-summary')));
              await tester.pumpAndSettle();
              expect(find.text('Надёжность сведений'), findsWidgets);
              Future<void> openField(String field) async {
                final row = find.byKey(ValueKey('reliability-field-$field'));
                await tester.ensureVisible(row);
                await tester.pumpAndSettle();
                await tester.tap(row);
                await tester.pumpAndSettle();
                expect(find.text('Область: здание, не организация внутри него.'),
                    findsOneWidget);
              }
              Future<void> closeDetails() async {
                Navigator.of(tester.element(
                  find.text('Область: здание, не организация внутри него.'),
                )).pop();
                await tester.pumpAndSettle();
              }
              await openField('purpose');
              expect(find.text('Дата проверки: 30.12.2026'), findsOneWidget);
              expect(find.text('Архивный источник'), findsWidgets);
              await closeDetails();
              await openField('original_purpose');
              expect(find.text('Другое назначение'), findsOneWidget);
              await closeDetails();
              await openField('years');
              expect(find.text('1890'), findsNothing);
              await closeDetails();
              final copied = <Object?>[];
              tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
                SystemChannels.platform,
                (call) async {
                  if (call.method == 'Clipboard.setData') {
                    copied.add((call.arguments as Map)['text']);
                  }
                  return null;
                },
              );
              addTearDown(
                () => tester.binding.defaultBinaryMessenger
                    .setMockMethodCallHandler(SystemChannels.platform, null),
              );
              await openField('address');
              expect(copied, isEmpty);
              await closeDetails();
              Navigator.of(tester.element(
                find.byKey(const ValueKey('reliability-field-address')),
              )).pop();
              await tester.pumpAndSettle();
              expect(find.byType(FactAccuracyBadge), findsNothing);
              expect(find.byType(BuildingReliabilitySummary), findsOneWidget);
              final copy = find.byKey(const ValueKey('house-copy-address'));
              await reveal(copy);
              expect(tester.getSize(copy).height, greaterThanOrEqualTo(44));
              await tester.tap(copy);
              await tester.pumpAndSettle();
              expect(copied, ['Новая улица, 1']);
              if (city != 'spb') {
                final disclosure = find.byKey(
                  const ValueKey('building-data-disclosure'),
                );
                await reveal(disclosure);
                expect(find.text('Additional archive link'), findsNothing);
                expect(find.textContaining('Координаты:'), findsNothing);
                final detailCalls = calls
                    .where(
                      (r) => r.url.path == '/v1/feature/${fixture.id(city)}',
                    )
                    .length;
                await tester.tap(find.text('Об источниках и данных'));
                await tester.pumpAndSettle();
                expect(find.text('Additional archive link'), findsOneWidget);
                expect(find.textContaining('Координаты:'), findsOneWidget);
                expect(
                  calls
                      .where(
                        (r) => r.url.path == '/v1/feature/${fixture.id(city)}',
                      )
                      .length,
                  detailCalls,
                );
                await reveal(disclosure);
                await tester.tap(find.text('Об источниках и данных'));
                await tester.pumpAndSettle();
                expect(find.text('Additional archive link'), findsNothing);
                expect(find.textContaining('Координаты:'), findsNothing);
              }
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
                  'sources': [
                    {
                      'url': 'https://archive.example/extra',
                      'title': 'Additional archive link',
                    },
                  ],
                  'site_info': {'name': fact('Чужой отель', 'verified')},
                });
              return http.Response('', 404);
            }),
          );
        },
      );
    }
  }
  for (final design in ['glass', 'classic']) {
    for (final width in [320.0, 390.0]) {
      testWidgets(
        '$design ${width.toInt()}px scale2: address evidence and copy are separate keyboard controls',
        (tester) async {
          tester.view.physicalSize = Size(width, 844);
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final semantics = tester.ensureSemantics();
          final copied = <Object?>[];
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            (call) async {
              if (call.method == 'Clipboard.setData') {
                copied.add((call.arguments as Map)['text']);
              }
              return null;
            },
          );
          addTearDown(
            () => tester.binding.defaultBinaryMessenger
                .setMockMethodCallHandler(SystemChannels.platform, null),
          );
          const address = 'Очень длинный исторический адрес, дом 17';
          final evidence = BuildingFact.fromJson(
            fact(address, 'source_reported'),
          );
          final glass = design == 'glass';
          final value = CopyAddressValue(
            address: address,
            style: const TextStyle(color: Colors.white, fontSize: 17),
            icon: Icons.copy,
          );
          await tester.pumpWidget(
            BlocProvider(
              create: (_) => AppearanceCubit(),
              child: MaterialApp(
                theme: glass
                    ? glassThemeData(Brightness.dark)
                    : ThemeData.dark(),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(disableAnimations: true),
                  child: child!,
                ),
                home: Scaffold(
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: glass
                        ? GlassHouseDetailRow(
                            icon: Icons.location_on,
                            title: 'Адрес',
                            value: address,
                            accuracy: evidence,
                            content: value,
                          )
                        : ClassicHouseDetailRow(
                            title: 'Адрес:',
                            value: address,
                            accuracy: evidence,
                            content: value,
                            stacked: true,
                          ),
                  ),
                ),
              ),
            ),
          );
          final copy = find.byKey(const ValueKey('house-copy-address'));
          expect(tester.getSize(copy).height, greaterThanOrEqualTo(44));
          expect(
            find.bySemanticsLabel('Скопировать адрес: $address'),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(RegExp('Адрес: Источник · не проверено')),
            findsOneWidget,
          );
          // The text of the row with its copy control, then the evidence.
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(copied, [address]);
          copied.clear();
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          final sheet = find.text(
            'Область: здание, не организация внутри него.',
          );
          expect(sheet, findsOneWidget);
          expect(copied, isEmpty);
          Navigator.of(tester.element(sheet)).pop();
          await tester.pumpAndSettle();
          expect(sheet, findsNothing);
          expect(tester.takeException(), isNull);
          semantics.dispose();
        },
      );
    }
  }
  for (final design in ['glass', 'classic']) {
    for (final width in [320.0, 390.0]) {
      testWidgets(
        '$design ${width.toInt()}px scale2: source disclosure supports keyboard and preserves action',
        (tester) async {
          tester.view.physicalSize = Size(width, 844);
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          var opened = 0;
          final glass = design == 'glass';
          await tester.pumpWidget(
            MaterialApp(
              theme: glass ? glassThemeData(Brightness.dark) : ThemeData.dark(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('Поиск фото временно приостановлен'),
                      BuildingDataDisclosure(
                        children: [
                          const Text('Полнота базы не подтверждена.'),
                          TextButton(
                            onPressed: () => opened++,
                            child: const Text('Полный источник'),
                          ),
                          const Text('Координаты: 55.75000, 37.62000'),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          expect(find.text('Полный источник'), findsNothing);
          expect(
            find.text('Поиск фото временно приостановлен'),
            findsOneWidget,
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(find.text('Полный источник'), findsOneWidget);
          expect(find.text('Координаты: 55.75000, 37.62000'), findsOneWidget);
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(opened, 1);
          await tester.tap(find.text('Об источниках и данных'));
          await tester.pumpAndSettle();
          expect(find.text('Полный источник'), findsNothing);
          expect(
            find.text('Поиск фото временно приостановлен'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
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
                      purposeView(
                        HouseData.fromJson({
                          ...raw('spb'),
                          'purpose_url': '/v1/purpose/fact-fixture',
                          'building_facts': {
                            'purpose': {'confidence': 'unknown'},
                            'original_purpose': {'confidence': 'unknown'},
                          },
                        }),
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
