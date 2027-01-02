import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/bloc/house/building_fact.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/house/house_data.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/building_search_result.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';

Map<String, dynamic> claim(String value, String match, {String precision = 'source_year_candidate'}) => {
  'value': value,
  'confidence': 'source_reported',
  'verified': false,
  'precision': precision,
  'evidence': 'mytishchi_reviewed_year',
  'source': {'url': 'https://prawdom.ru/dom.php?hm=very-voloshinoj-234600046_14', 'title': 'Reviewed source', 'match': match},
};

HouseData fixture(Map<String, dynamic> facts) => HouseData.fromJson({
  'city_id': 'msk',
  'feature_id': 'msk-osm-way-51818271',
  'r_name': 'Здание',
  'r_adress': '',
  'building_facts': facts,
}, cityId: 'msk');

Map<String, dynamic> candidate(List<Map<String, dynamic>> sources) => {
  if (sources.length == 1) 'value': sources.single['value'],
  'confidence': sources.length == 1 ? 'source_reported' : 'conflict',
  if (sources.length > 1) 'conflict': true,
  'sources': sources,
};

void main() {
  test('expanded candidates stay contextual, including conflicting source dates', () {
    for (final sources in [
      [claim('1932', 'mytishchi_review_literal')],
      [claim('1975', 'mytishchi_review_probable_building')],
      [claim('1997', 'mytishchi_review_floor_mismatch')],
      [claim('2014', 'mytishchi_review_conflict'), claim('2015', 'mytishchi_review_conflict')],
    ]) {
      final raw = fixture({'years': {'confidence': 'unknown'}, 'year_candidate': candidate(sources)});
      final expanded = applyBuildingResearch(raw, null, raw.buildingFacts);
      final rows = buildingCardFacts(expanded, null);
      final review = rows.singleWhere((row) => row.field == 'year_candidate');
      expect(review.title, 'Возможный год постройки');
      expect(review.value, sources.map((s) => s['value']).join(' или '));
      expect(review.note, contains(sources.length > 1 ? 'расходятся' : 'Кандидат'));
      expect(primaryYearText(rows.singleWhere((row) => row.field == 'years')), isEmpty);
      final missing = SearchMissingFacts(rows, {});
      expect(missing.yearUnknown, true);
      expect(missing.unknown, isNot(contains('year_candidate')));
      expect(buildingReliabilityFields(expanded, rows).singleWhere((r) => r.field == 'year_candidate').fact.sources, hasLength(sources.length));

      for (final strict in [false, true]) {
        final hidden = filteredResearchFields(raw, raw.buildingFacts, strict: strict, balanced: !strict);
        expect(hidden, contains('year_candidate'));
        final projected = applyBuildingResearch(raw, null, raw.buildingFacts, strict: strict, balanced: !strict);
        final visible = buildingCardFacts(projected, null);
        expect(visible.any((f) => f.field == 'year_candidate'), false);
        expect(projected.accuracy('year_candidate')?.sources, isEmpty);
        expect(SearchMissingFacts(visible, hidden).yearUnknown, true);
        expect(buildingReliabilityFields(projected, visible, filteredFields: hidden).singleWhere((r) => r.field == 'year_candidate').filtered, true);
        final stale = applyBuildingResearch(raw, null, {'year_candidate': const BuildingFact()}, strict: strict, balanced: !strict, serverFiltered: {'year_candidate'});
        expect(stale.accuracy('year_candidate')?.value, isNull);
        expect(stale.accuracy('year_candidate')?.sources, isEmpty);
      }
    }
  });

  test('near register citation is expanded-only; same OSM year remains in balanced', () {
    final raw = fixture({'years': {'value': '1964', 'confidence': 'source_reported', 'sources': [
      claim('1964', 'building_footprint', precision: 'exact_year'),
      claim('1964', 'mytishchi_register_near', precision: 'source_building_year'),
    ]}});
    final expanded = applyBuildingResearch(raw, null, raw.buildingFacts);
    expect(expanded.accuracy('years')?.sources, hasLength(2));
    final balanced = applyBuildingResearch(raw, null, raw.buildingFacts, balanced: true);
    expect(balanced.accuracy('years')?.sources.single.match, 'building_footprint');
    expect(primaryYearText(buildingCardFacts(balanced, null).singleWhere((r) => r.field == 'years')), '1964');
    final strict = applyBuildingResearch(raw, null, raw.buildingFacts, strict: true);
    expect(primaryYearText(buildingCardFacts(strict, null).singleWhere((r) => r.field == 'years')), isEmpty);
    expect(SearchMissingFacts(buildingCardFacts(strict, null), {'years'}).hiddenNames, 'год постройки');
  });

  testWidgets('candidate evidence explains matching scope and uncertainty', (tester) async {
    for (final (match, text) in [
      ('mytishchi_review_literal', 'Точный адрес и этажность'),
      ('mytishchi_review_probable_building', 'адрес дублирован'),
      ('mytishchi_review_floor_mismatch', 'этажность в источниках расходится'),
      ('mytishchi_review_conflict', 'непроверенные даты двух источников расходятся'),
    ]) {
      final fact = BuildingFact.fromJson(candidate([claim('1975', match)]));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () => openFactEvidence(context, field: 'Возможный год постройки', fact: fact),
        child: const Text('Посмотреть источник'),
      )))));
      await tester.tap(find.text('Посмотреть источник'));
      await tester.pumpAndSettle();
      expect(find.textContaining(text), findsOneWidget);
      expect(find.textContaining('Кандидат для проверки'), findsOneWidget);
      expect(find.textContaining('Область: возможный год'), findsOneWidget);
      expect(find.textContaining('исторический факт не подтверждён независимо'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('near register explains precise match and construction year semantics', (tester) async {
    final fact = BuildingFact.fromJson(candidate([claim('1964', 'mytishchi_register_near', precision: 'source_building_year')]));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => openFactEvidence(context, field: 'Год постройки', fact: fact),
      child: const Text('Посмотреть источник'),
    )))));
    await tester.tap(find.text('Посмотреть источник'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Точка рядом с контуром; вероятное соответствие'), findsOneWidget);
    expect(find.textContaining('Год постройки по источнику'), findsOneWidget);
    expect(find.textContaining('исторический факт не подтверждён независимо'), findsOneWidget);
  });

}
