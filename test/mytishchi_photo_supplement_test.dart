import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/api/owner_http.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/building_fact.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/house/building_share_target.dart';
import 'package:steriaf/bloc/house/house_data.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/glass/glass_house_morph.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/building_reliability.dart';
import 'package:steriaf/ui/widgets/building_search_result.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';
import 'package:steriaf/ui/widgets/map_building_preview.dart';
import 'package:steriaf/ui/widgets/map_building_read.dart';
import 'package:steriaf/ui/widgets/photo_attribution.dart';
import 'owner_access_gate_test.dart' as gate;
import 'metropolises_test.dart' as catalog;

const historyId = 'msk-osm-way-1424757398';
const dachaId = 'msk-osm-way-143812937';
const repnevId = 'msk-osm-way-995878022';
const matrosovId = 'msk-osm-way-1555328948';
const towerId = 'msk-osm-way-395004956';
const courtId = 'msk-osm-way-127293015';
const domofotoPage = 'https://domophoto.ru/photo/329236/';
const historyScope = "Историческое фото: здание в процессе строительства. Это не современный фасад. Искомый корпус — центральная красная башня. Дата по источнику (может быть датой загрузки). Уменьшенная копия без кадрирования.";
const addressField = 'address_candidate';
const sourcePrecision = 'source_building_address_candidate';

String mediaId(String city, String id) =>
    '$city-${sha256.convert(utf8.encode('$city/$id')).toString().substring(0, 16)}';

Map<String, dynamic> historyPhoto({String city = 'msk', String id = historyId}) => {
  'url': '/v1/photo/${mediaId(city, id)}',
  'page': domofotoPage, 'author': 'scriper',
  'license': 'CC BY-SA 4.0', 'license_url': 'https://creativecommons.org/licenses/by-sa/4.0/',
  'capture_date': '25 декабря 2024 г.', 'visual_scope': historyScope,
  'current_appearance_verified': false,
};

Map<String, dynamic> commonsPhoto(String id) => {
  'url': '/v1/photo/${mediaId('msk', id)}',
  'page': 'https://commons.wikimedia.org/wiki/File:1-%D0%B9_%D0%BF%D1%80-%D0%B4_%D0%9C%D0%B0%D1%82%D1%80%D0%BE%D1%81%D0%BE%D0%B2%D0%B0_3,_%D0%B6%D0%B8%D0%BB%D0%BE%D0%B9_%D0%B4%D0%BE%D0%BC,_1949%D0%B3_-_panoramio.jpg',
  'author': 'salech hcelas', 'license': 'CC BY 3.0',
  'license_url': 'https://creativecommons.org/licenses/by/3.0',
  'visual_scope': "Двухэтажный жилой дом; адрес из источника хранится отдельно, в OSM отсутствует. Современное состояние фасада не подтверждено. Дата по источнику: 18 марта 2012 (дата первоначальной загрузки файла на вики); дата съёмки неизвестна. Уменьшенная копия без кадрирования.",
  'current_appearance_verified': false,
};

Map<String, dynamic> source(String value, String precision, String url, String title) => {
  'value': value, 'confidence': 'source_reported', 'verified': false,
  'precision': precision, 'evidence': 'mytishchi_supplemental_review',
  'source': {'url': url, 'title': title, 'match': 'reviewed_exact_subject'},
};
Map<String, dynamic> fact(Map<String, dynamic> claim) => {
  'value': claim['value'], 'confidence': 'source_reported', 'sources': [claim],
};

Map<String, dynamic> fixture(String id, Map<String, dynamic> facts,
    {String? address, Map<String, dynamic>? photo, String city = 'msk', String district = 'mytishchi'}) => {
  'city_id': city, 'feature_id': id, 'district_id': district,
  'r_name': '', 'r_adress': address ?? '',
  'lat': 55.917266845703125, 'lon': 37.73945617675781,
  'building_facts': {
    'address': address == null ? {'confidence': 'unknown'} :
      {'value': address, 'confidence': 'map_derived'},
    ...facts,
  },
  if (photo != null) 'photo': photo,
};

HouseData house(String id, Map<String, dynamic> facts,
    {String? address, Map<String, dynamic>? photo}) =>
    HouseData.fromJson(fixture(id, facts, address: address, photo: photo), cityId: 'msk');

void main() {
  test('real reviewed Domofoto uses exact proxy, source, attribution and allowed district only', () {
    final raw = fixture(historyId, {}, address: 'Мытищи, Юбилейная улица, 18', photo: historyPhoto());
    final good = HouseData.fromJson(raw, cityId: 'msk');
    expect(good.photo?.credit, 'scriper, CC BY-SA 4.0, Домофото');
    expect(good.photo?.captureDate, '25 декабря 2024 г.');
    expect(good.photo?.captureDateLabel, 'Дата по источнику: 25 декабря 2024 г.');
    expect(good.photo?.visualScope, historyScope);
    expect(good.photo?.currentAppearanceVerified, false);
    expect(good.photo?.page.toString(), domofotoPage);
    expect(good.photo?.url, '/v1/photo/${mediaId('msk', historyId)}');
    expect(good.photo?.isReviewedDomofoto, true);
    expect(good.photoReference, isNull, reason: 'publication is not discovery');
    expect(HousePhotoReference.safeSource(domofotoPage), isNull);
    expect(houseMorphIdentity(good), 'msk:feature:$historyId');
    final alias = house('msk-osm-way-37516938', {}, photo: {
      'url': '/v1/photo/${mediaId('msk', 'msk-osm-way-37516938')}',
      ...{"page": "https://xn--d1aqfbaa1ao.xn--p1ai/photo/340594/", "author": "scriper", "license": "CC BY-SA 4.0", "license_url": "https://creativecommons.org/licenses/by-sa/4.0/", "capture_date": "18 марта 2026 г.", "visual_scope": "Датированный внешний вид здания. Современное состояние фасада не подтверждено. Дата по источнику (может быть датой загрузки). Уменьшенная копия без кадрирования.", "current_appearance_verified": false},
    });
    expect(alias.photo?.credit, 'scriper, CC BY-SA 4.0, Домофото');
    expect(alias.photo?.page.host, 'xn--d1aqfbaa1ao.xn--p1ai');
    expect(alias.photo?.isReviewedDomofoto, true);
    expect(houseMorphIdentity(alias), 'msk:feature:msk-osm-way-37516938');

    expect(houseMorphIdentity(HouseData(name: good.name, address: good.address,
        cityId: 'msk', featureId: historyId, photo: good.photo)), isNull);
    for (final page in [
      'http://domophoto.ru/photo/329236/', 'https://domophoto.ru:444/photo/329236/',
      'https://user@domophoto.ru/photo/329236/', 'https://domophoto.ru/photo/329236/?q=1',
      'https://domophoto.ru/photo/329236/#frag', 'https://domophoto.ru/photo/329236.jpg',
      'https://domophoto.ru/photo/0/', 'https://domophoto.ru/building/389324/',
      'https://evil.domophoto.ru/photo/329236/', 'https://domophoto.ru.evil.test/photo/329236/',
      'https://xn--d1aqfbaa1ao.xn--p1ai/photo/340594/?q=1',
    ]) {
      expect(HousePhoto.isReviewedDomofotoPage(Uri.tryParse(page)), false);
      final broken = HouseData.fromJson({...raw, 'photo': {...historyPhoto(), 'page': page}}, cityId: 'msk');
      expect(broken.photo, isNull, reason: page);
    }
    for (final changes in [
      {'url': '/v1/photo/wrong'}, {'url': 'https://domophoto.ru/photo/03/29/23/329236.jpg'},
      {'author': ''}, {'license': 'Unknown'}, {'license_url': 'https://example.org/terms'},
    ]) {
      expect(HouseData.fromJson({...raw, 'photo': {...historyPhoto(), ...changes}},
          cityId: 'msk').photo, isNull, reason: '$changes');
    }
    expect(HouseData.fromJson({...raw, 'district_id': 'other'}, cityId: 'msk').photo, isNull);
    expect(HouseData.fromJson({...raw, 'feature_id': 'msk-osm-way-1'}, cityId: 'msk').photo, isNull);
    expect(HouseData.fromJson(fixture('bangkok-osm-way-1', {}, city: 'bangkok',
        photo: historyPhoto(city: 'bangkok', id: 'bangkok-osm-way-1')), cityId: 'bangkok').photo, isNull);
    final commons = house(matrosovId, {}, photo: commonsPhoto(matrosovId));
    expect(commons.photo?.credit, contains('Викисклад'));
    expect(commons.photo?.isReviewedDomofoto, false);
    expect(houseMorphIdentity(commons), 'msk:feature:$matrosovId');
    expect(commons.photo?.captureDate, isNull);
    expect(commons.photo?.captureDateLabel, isNull);
    expect(commons.photo?.visualScope, isNot(contains('Матросова')));
    final previous = HousePhoto.fromJson({...historyPhoto(), 'visual_scope': 'Историческое фото.'});
    expect(previous.captureDateLabel, 'Дата съёмки по источнику: 25 декабря 2024 г.');
  });

  test('reviewed Domofoto exact photo is accepted in featured and ordinary catalog once', () async {
    final raw = fixture(historyId, {'name': {'value': 'Мытищи, Юбилейная улица, 18', 'confidence': 'map_derived'}}, address: 'Мытищи, Юбилейная улица, 18', photo: historyPhoto());
    final commons = fixture(matrosovId, {'name': {'value': 'Точный объект', 'confidence': 'map_derived'}},
        photo: commonsPhoto(matrosovId));
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      final result = await CityFeatureRepository().houses('msk');
      expect(result.featured.map((h) => h.featureId), [historyId, matrosovId]);
      expect(result.featured.first.photo?.page.toString(), domofotoPage);
      expect(result.featured.last.photo?.credit, contains('Викисклад'));
      expect(result.houses.single.photo?.credit, contains('Домофото'));
      expect(requests.single.method, 'GET');
    }, () => MockClient((r) async {
      requests.add(r);
      return catalog.jsonResponse({'houses': [raw], 'featured_houses': [
        raw, raw, commons, {...raw, 'district_id': 'other'},
        {...raw, 'photo': {...historyPhoto(), 'page': 'https://domophoto.ru/building/389324/'}},
      ], 'total': 1});
    }));
  });

  test('four reviewed years/periods retain their exact literal in full and short map cards', () {
    for (final (id, value, precision, url) in [
      (dachaId, 'конец XIX – начало XX вв.', 'source_construction_period_current_building', 'https://mosreg.ru/download/document/1361144'),
      (repnevId, '1910-е годы', 'source_construction_period_current_building', 'https://mosreg.ru/download/document/1361771'),
      (matrosovId, '1949', 'source_building_year', 'https://tochno.st/datasets/gisgkh'),
      (towerId, '1896–1898', 'construction_year_range', 'https://mosreg.ru/download/document/1133269'),
    ]) {
      final raw = house(id, {'years': fact(source(value, precision, url, 'Открытый источник'))});
      for (final mode in [ResearchAccuracy.balanced, ResearchAccuracy.expanded, ResearchAccuracy.strict]) {
        final strict = mode == ResearchAccuracy.strict;
        final h = applyBuildingResearch(raw, null, raw.buildingFacts, strict: strict, balanced: mode == ResearchAccuracy.balanced);
        final rows = buildingCardFacts(h, null);
        final year = rows.singleWhere((r) => r.field == 'years');
        expect(primaryYearText(year), strict ? '' : value);
        final preview = MapBuildingPreviewData.from(MapBuildingReadSnapshot(seed: raw,
          status: MapBuildingReadStatus.ready), mode);
        expect(preview.yearText, strict ? 'Год скрыт точностью' : value);
        if (!strict) {
          expect(year.accuracy?.sources.single.url?.toString(), url);
          expect(year.accuracy?.sources.single.precision, precision);
          expect(year.accuracy?.confidence, BuildingFactConfidence.sourceReported);
          expect(year.accuracy?.sources.single.verifiedClaim, false);
        } else {
          expect(year.accuracy?.sources, isEmpty);
        }
      }
    }
  });

  test('three recovered source addresses never replace OSM address/title/pin/share or become search results', () {
    for (final (id, rawAddress, candidate) in [
      (matrosovId, null, 'Мытищи, 1-й проезд Матросова, 3'),
      (towerId, null, 'Мытищи, улица Колонцова, строение 4/95'),
      (courtId, 'Мытищи, улица Абрамова, 1/15', 'Мытищи, улица Колонцова, 15'),
    ]) {
      final raw = house(id, {addressField: fact(source(candidate, sourcePrecision,
          'https://mosreg.ru/download/document/1133269', 'Открытый источник')),
        'years': {'confidence': 'unknown'}}, address: rawAddress);
      final expanded = applyBuildingResearch(raw, null, raw.buildingFacts);
      final beforeLink = BuildingShareTarget.forHouse(raw)!.link(Uri.parse('https://steria.example/'));
      final beforeRoute = buildingDirections(raw);
      final rows = buildingCardFacts(expanded, null);
      expect(expanded.address, rawAddress ?? '');
      expect(expanded.name, raw.name);
      expect(buildingDirections(expanded), beforeRoute);
      expect(BuildingShareTarget.forHouse(expanded)!.link(Uri.parse('https://steria.example/')), beforeLink);
      final row = rows.singleWhere((r) => r.field == addressField);
      expect(row.title, 'Адрес по источнику');
      expect(row.value, candidate);
      expect(row.note, contains('адрес на карте и маршрут не изменены'));
      expect(SearchMissingFacts(rows, {}).yearUnknown, true);
      expect(SearchMissingFacts(rows, {}).unknown, isNot(contains(addressField)));
      expect(SearchMissingFacts(rows, {}).unknown.contains('address'), rawAddress == null);
      final context = buildingReliabilityFields(expanded, rows).singleWhere((r) => r.field == addressField);
      expect(context.fact.sources.single.precision, sourcePrecision);
      final map = MapBuildingPreviewData.from(MapBuildingReadSnapshot(seed: raw, status: MapBuildingReadStatus.ready),
          ResearchAccuracy.expanded);
      expect(map.summary, isNot(contains(candidate)));
      expect(map.title, isNot(candidate));
      expect(map.rows.any((r) => r.field == addressField), false);
      for (final strict in [false, true]) {
        final hidden = filteredResearchFields(raw, raw.buildingFacts, strict: strict, balanced: !strict);
        expect(hidden, contains(addressField));
        final h = applyBuildingResearch(raw, null, raw.buildingFacts, strict: strict, balanced: !strict);
        expect(h.accuracy(addressField)?.value, isNull);
        expect(h.accuracy(addressField)?.sources, isEmpty);
        expect(h.address, rawAddress ?? '');
        expect(buildingCardFacts(h, null).any((r) => r.field == addressField), false);
        final stale = buildingReliabilityFields(raw, rows, filteredFields: hidden).singleWhere((r) => r.field == addressField);
        expect(stale.filtered, true);
        expect(stale.fact.value, isNull);
        expect(stale.fact.sources, isEmpty);
        final hiddenOnly = applyBuildingResearch(raw, null, {},
            strict: strict, balanced: !strict, serverFiltered: {addressField});
        expect(hiddenOnly.accuracy(addressField)?.value, isNull);
      }
      expect(applyBuildingResearch(raw, null, {}, serverFiltered: {addressField})
          .accuracy(addressField)?.sources, isEmpty);
      final answer = BuildingResearchAnswer.parse({
        'city': 'msk', 'id': id, 'status': 'partial', 'search_available': true,
        'building_facts': {addressField: fact(source(candidate, sourcePrecision, 'https://example.org/address', 'Источник'))},
        'found_fields': [addressField, 'years'], 'missing_fields': [addressField, 'style'],
        'filtered_fields': [addressField],
      }, BuildingResearchIdentity('msk', id));
      expect(answer?.found, ['years']);
      expect(answer?.missing, ['style']);
      expect(answer?.filtered, [addressField]);
    }
  });

  test('conflicting contextual addresses remain two source alternatives and no authoritative address', () {
    // Defensive future malformed/conflicting envelope, not an imported
    // claim. The three approved addresses each have one reported value.
    final claims = [
      source('Адрес источника A', sourcePrecision, 'https://example.org/address-a', 'Первый источник'),
      source('Адрес источника B', sourcePrecision, 'https://example.org/address-b', 'Второй источник'),
    ];
    final raw = house(towerId, {addressField: {
      'confidence': 'conflict', 'conflict': true, 'sources': claims,
    }, 'years': {'confidence': 'unknown'}});
    final expanded = applyBuildingResearch(raw, null, raw.buildingFacts);
    final rows = buildingCardFacts(expanded, null);
    final contextual = rows.singleWhere((row) => row.field == addressField);
    expect(contextual.value, 'Адрес источника A или Адрес источника B');
    expect(contextual.accuracy?.conflict, true);
    expect(contextual.accuracy?.value, isNull);
    expect(expanded.name, raw.name);
    expect(expanded.address, isEmpty);
    expect(buildingDirections(expanded), buildingDirections(raw));
    final missing = SearchMissingFacts(rows, {});
    expect(missing.nothingKnown, true);
    expect(missing.unknown, containsAll(['address', 'years']));
    expect(missing.unknown, isNot(contains(addressField)));
    for (final strict in [false, true]) {
      final hidden = filteredResearchFields(raw, raw.buildingFacts,
          strict: strict, balanced: !strict);
      expect(hidden, contains(addressField));
      final projected = applyBuildingResearch(raw, null, raw.buildingFacts,
          strict: strict, balanced: !strict);
      final projectedRows = buildingCardFacts(projected, null);
      expect(projectedRows.any((r) => r.field == addressField), false);
      final redacted = buildingReliabilityFields(projected, projectedRows, filteredFields: hidden)
          .singleWhere((r) => r.field == addressField);
      expect(redacted.fact.value, isNull);
      expect(redacted.fact.sources, isEmpty);
    }
  });

  testWidgets('stale expanded address row and source are immediately hidden by accuracy marker', (tester) async {
    final raw = house(courtId, {addressField: fact(source('Мытищи, улица Колонцова, 15',
        sourcePrecision, 'https://mitishy--mo.sudrf.ru/modules.php?name=info_court&rid=1', 'Суд'))},
        address: 'Мытищи, улица Абрамова, 1/15');
    Widget card(Set<String> filtered) => MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: BuildingCardFacts(house: raw, facts: buildingCardFacts(raw, null),
        filteredFields: filtered, row: (_, f) => Text(f.value)),
    )));
    await tester.pumpWidget(card({}));
    expect(find.text('Мытищи, улица Колонцова, 15'), findsOneWidget);
    await tester.pumpWidget(card({addressField}));
    await tester.pump();
    expect(find.text('Мытищи, улица Колонцова, 15'), findsNothing);
    final r = tester.widget<BuildingReliabilitySummary>(find.byType(BuildingReliabilitySummary))
      .fields.singleWhere((f) => f.field == addressField);
    expect(r.filtered, true);
    expect(r.fact.value, isNull);
    expect(r.fact.sources, isEmpty);
  });

  testWidgets('period and separate address source sheets explain exact provenance', (tester) async {
    for (final (value, precision, label) in [
      ('конец XIX – начало XX вв.', 'source_construction_period_current_building', 'Период строительства по источнику, не точный год'),
      ('1896–1898', 'construction_year_range', 'Диапазон лет постройки по источнику'),
      ('Мытищи, улица Колонцова, 15', sourcePrecision, 'Отдельный адрес по источнику; адрес на карте не заменён'),
    ]) {
      final claim = BuildingFact.fromJson(fact(source(value, precision,
          'https://mosreg.ru/download/document/1133269', 'Распоряжение ГУКН')));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () => openFactEvidence(context, field: precision == sourcePrecision ? 'Адрес по источнику' : 'Год постройки', fact: claim),
        child: const Text('Источник'),
      )))));
      await tester.tap(find.text('Источник')); await tester.pumpAndSettle();
      expect(find.textContaining(label), findsOneWidget);
      expect(find.textContaining('Точный объект по сопоставлению контура и источника'), findsOneWidget);
      expect(find.textContaining('исторический факт не подтверждён независимо'), findsOneWidget);
      if (precision == sourcePrecision) {
        expect(find.textContaining('исходный адрес на карте не изменён'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox.shrink()); await tester.pumpAndSettle();
    }
  });

  for (final glass in [false, true]) {
    testWidgets('photo attribution in ${glass ? "glass" : "classic"} explicitly distinguishes construction, upload date and source', (tester) async {
      final historical = house(historyId, {}, photo: historyPhoto()).photo!;
      final upload = house(matrosovId, {}, photo: commonsPhoto(matrosovId)).photo!;
      await tester.pumpWidget(MaterialApp(theme: glass ? glassThemeData(Brightness.dark) : ThemeData.light(),
        home: Scaffold(body: Column(children: [
          PhotoAttribution(photo: historical), PhotoAttribution(photo: upload),
        ]))));
      expect(find.text('scriper, CC BY-SA 4.0, Домофото'), findsOneWidget);
      expect(find.text('Дата по источнику: 25 декабря 2024 г.'), findsOneWidget);
      expect(find.text('Дата съёмки по источнику: 25 декабря 2024 г.'), findsNothing);
      expect(find.text(historyScope), findsOneWidget);
      expect(find.textContaining('Дата по источнику: 18 марта 2012 (дата первоначальной загрузки файла на вики); дата съёмки неизвестна'), findsOneWidget);
      expect(find.textContaining('Дата съёмки по источнику: 18 марта'), findsNothing);
      expect(find.text('Текущий внешний вид не подтверждён.'), findsNWidgets(2));
      expect(find.text('Условия лицензии'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  }

  final pixel = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
  for (final design in ['glass','classic']) {
    for (final owner in [false,true]) {
      testWidgets('actual shared $design ${owner ? "owner" : "guest"} Domofoto photo and provenance use exact proxy only', (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design, 'appearance.animations': false,
          'location.city': 'msk', 'location.research_accuracy': 'expanded',
          'account.session': owner ? 'fixture-owner' : 'fixture-guest',
        });
        final raw = fixture(historyId, {'years': {'confidence': 'unknown'}},
            address: 'Мытищи, Юбилейная улица, 18', photo: historyPhoto());
        final calls = <http.Request>[];
        final address = gate.publicSite.replace(queryParameters: {'city':'msk','building':historyId});
        await http.runWithClient(() async {
          final (account, policy) = await gate.mount(tester, address: address, design: design);
          final card = find.byType(BuildingCardFacts);
          final reliability = find.byType(BuildingReliabilitySummary);
          final proxy = '/v1/photo/${mediaId('msk',historyId)}';
          // A native fake clock cannot settle a real platform image decoder
          // (the loading indicator keeps scheduling frames). Await the
          // actual card, chosen accuracy and exact media admission instead.
          // The compiled Web test independently waits for decoded bytes.
          Future<BuildingReliabilitySummary> ready(ResearchAccuracy mode) async {
            for (var i = 0; i < 80; i++) {
              await tester.pump(const Duration(milliseconds: 50));
              if (card.evaluate().length == 1 &&
                  reliability.evaluate().length == 1 &&
                  tester.widget<BuildingCardFacts>(card).mode == mode &&
                  calls.any((r) => r.method == 'GET' && r.url.path == proxy)) {
                final summary = tester.widget<BuildingReliabilitySummary>(reliability);
                if (summary.photo?.page.toString() == domofotoPage) return summary;
              }
            }
            fail('Expected shared card, accuracy $mode and exact photo GET; requests: ${calls.map((r) => '${r.method} ${r.url.path}').join(', ')}');
          }
          await ready(ResearchAccuracy.expanded);
          expect(policy.isOpen, owner);
          expect(policy.isGuest, !owner);
          final cubit = tester.element(card).read<CityCubit>();
          for (final mode in [ResearchAccuracy.expanded, ResearchAccuracy.strict, ResearchAccuracy.expanded]) {
            await cubit.setResearchAccuracy(mode);
            final summary = await ready(mode);
            expect(summary.photo?.page.toString(), domofotoPage);
            expect(summary.photo?.credit, 'scriper, CC BY-SA 4.0, Домофото');
            expect(summary.photo?.visualScope, historyScope);
            expect(summary.photo?.url, proxy);
          }
          expect(calls.every((r) => r.method == 'GET'), true);
          expect(calls.any((r) => r.url.path == '/v1/feature/$historyId'), true);
          expect(calls.where((r) => r.url.host == 'domophoto.ru'), isEmpty);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());await tester.pump();
          await account.close();OwnerAccessTransport.active = null;
        }, () => MockClient((r) async {
          calls.add(r);
          if(r.url.path == '/v1/auth')return catalog.jsonResponse({'providers':['yandex'],'guest_read_only':true});
          if(r.url.path == '/v1/auth/owner')return owner ? catalog.jsonResponse({'owner':true}):http.Response('{}',403);
          if(r.url.path == '/v1/cities')return catalog.jsonResponse(catalog.catalog());
          if(r.url.path == '/v1/city/houses')return catalog.jsonResponse({'houses':[],'total':0});
          if(r.url.path == '/v1/feature/$historyId')return catalog.jsonResponse({
            ...catalog.detail('msk'),'id':historyId,'name':'','address':'Мытищи, Юбилейная улица, 18',
            'house':raw,'info':{},'building_facts':raw['building_facts'],'status':'metadata_only',
          });
          if(r.url.path == '/v1/building-research/$historyId')return catalog.jsonResponse({
            'city':'msk','id':historyId,'status':'partial','accuracy':r.url.queryParameters['accuracy'],
            'search_available':false,'entry_available':false,'reason':'public_read_only',
            'building_facts':raw['building_facts'],'missing_fields':['years'],
          });
          if(r.url.path == '/v1/photo/${mediaId('msk',historyId)}')return http.Response.bytes(pixel,200,headers:{'content-type':'image/png'});
          return http.Response('',404);
        }));
      });
    }
  }
}
