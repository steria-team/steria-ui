import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/bloc/house/building_fact.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/house/house_data.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';

const heritage = 'Phra Sumen Fort: в реестре, публикация 26.03.2001';
const condo = 'Ivy Sathorn: 25.12.2009, № 13/2552';

Map<String, dynamic> notice(String value, String match, String precision) => {
  'value': value,
  'confidence': 'source_reported',
  'sources': [
    {
      'value': value,
      'confidence': 'source_reported',
      'verified': false,
      'precision': precision,
      'evidence': 'thai_reviewed_register',
      'source': {
        'url': 'https://data.go.th/en/dataset/gis-finearts',
        'title': 'Fine Arts Department / BKKx',
        'match': match,
      },
    },
  ],
};

HouseData fixture(Map<String, dynamic> facts) => HouseData.fromJson({
  'city_id': 'bangkok',
  'feature_id': 'bangkok-osm-way-107936513',
  'r_name': 'Форт',
  'r_adress': '',
  'building_facts': facts,
}, cityId: 'bangkok');

void main() {
  test('Thai notices stay separately labeled and unavailable in strict mode', () {
    for (final (key, value, title, match, precision) in const [
      ('heritage_status', heritage, 'Реестр памятников', 'thai_register_probable_point', 'heritage_register_notice'),
      ('heritage_status', heritage, 'Реестр памятников', 'thai_register_probable_id', 'heritage_register_notice'),
      ('heritage_status', heritage, 'Реестр памятников', 'thai_register_osm_id', 'heritage_register_notice'),
      ('heritage_status', heritage, 'Реестр памятников', 'thai_register_point_name', 'heritage_register_notice'),
      ('condominium_registered', condo, 'Регистрация кондоминиума', 'thai_register_condo_name', 'condominium_registration_notice'),
    ]) {
      final raw = fixture({key: notice(value, match, precision)});
      final inExpanded = applyBuildingResearch(raw, null, raw.buildingFacts);
      final rows = buildingCardFacts(inExpanded, null);
      expect(rows.singleWhere((row) => row.field == key).title, title);
      expect(rows.singleWhere((row) => row.field == key).value, value);
      expect(primaryYearText(rows.singleWhere((row) => row.field == 'years')), isEmpty);
      expect(inExpanded.accuracy(key)?.sources.single.match, match);
      expect(buildingReliabilityFields(inExpanded, rows).singleWhere((row) => row.field == key).fact.value, value);

      final probable = match.startsWith('thai_register_probable_');
      final balancedHidden = filteredResearchFields(raw, raw.buildingFacts, balanced: true);
      final balanced = applyBuildingResearch(raw, null, raw.buildingFacts, balanced: true);
      final balancedRows = buildingCardFacts(balanced, null);
      if (probable) {
        expect(balancedHidden, contains(key));
        expect(balancedRows.map((row) => row.field), isNot(contains(key)));
        expect(balanced.accuracy(key)?.sources, isEmpty);
        expect(balanced.accuracy(key)?.value, isNull);
        // A stale expanded detail must not resurrect a server-hidden notice.
        final serverFiltered = applyBuildingResearch(raw, null,
          {key: const BuildingFact()}, balanced: true, serverFiltered: {key});
        expect(serverFiltered.accuracy(key)?.value, isNull);
      } else {
        expect(balancedHidden, isNot(contains(key)));
        expect(balancedRows.singleWhere((row) => row.field == key).value, value);
      }
      final hidden = filteredResearchFields(raw, raw.buildingFacts, strict: true);
      expect(hidden, contains(key));
      final strict = applyBuildingResearch(raw, null, raw.buildingFacts, strict: true);
      final strictRows = buildingCardFacts(strict, null);
      expect(strictRows.map((row) => row.field), isNot(contains(key)));
      expect(strict.accuracy(key)?.value, isNull);
      final reliability = buildingReliabilityFields(strict, strictRows, filteredFields: hidden).singleWhere((row) => row.field == key);
      expect(reliability.filtered, true);
      expect(reliability.fact.value, isNull);
    }
    final empty = buildingCardFacts(fixture({}), null);
    expect(empty.map((row) => row.field), isNot(contains('heritage_status')));
    expect(empty.map((row) => row.field), isNot(contains('condominium_registered')));
  });

  testWidgets('register evidence distinguishes match and registration from building year', (tester) async {
    final cases = [
      ('thai_register_osm_id', 'Название и идентификатор контура OSM;', false),
      ('thai_register_point_name', 'Координата реестра и название контура OSM;', false),
      ('thai_register_probable_id', 'Возможное соответствие: идентификатор OSM,', true),
      ('thai_register_probable_point', 'Возможное соответствие: точка внутри контура,', true),
      ('thai_register_condo_name', 'Название, район и один зарегистрированный корпус;', false),
    ];
    for (final (match, label, probable) in cases) {
      final isCondo = match == 'thai_register_condo_name';
      final field = isCondo ? 'Регистрация кондоминиума' : 'Реестр памятников';
      final fact = BuildingFact.fromJson(notice(isCondo ? condo : heritage, match,
          isCondo ? 'condominium_registration_notice' : 'heritage_register_notice'));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () => openFactEvidence(context, field: field, fact: fact),
        child: const Text('Источники записи'),
      )))));
      await tester.tap(find.text('Источники записи'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Сопоставление: $label'), findsOneWidget);
      expect(find.textContaining('не год постройки'), findsOneWidget);
      expect(find.textContaining('Сведения реестра; источник и привязка проверены'), findsOneWidget);
      if (probable) {
        expect(find.textContaining('возможная связь здания с записью реестра'), findsOneWidget);
      } else {
        expect(find.textContaining('Область: здание'), findsOneWidget);
      }
      // Reset app between evidence sheets: no stale provenance in next case.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
}
