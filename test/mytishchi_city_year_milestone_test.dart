import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/api/owner_http.dart';
import 'owner_access_gate_test.dart' as gate;
import 'metropolises_test.dart' as catalog;
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/building_fact.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/house/house_data.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/building_reliability.dart';
import 'package:steriaf/ui/widgets/building_search_result.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';

const milestone = 'osm_start_date_milestone';
const knownId = 'msk-osm-relation-12511483';
const probableId = 'msk-osm-relation-17368964';
const unaddressedId = 'msk-osm-way-111477881';
const title = 'OpenStreetMap: дата start_date, не год постройки';
const osmUrl = 'https://www.openstreetmap.org/relation/12511483';

Map<String, dynamic> source(String value, String match, String precision, {
  String url = 'https://tochno.st/datasets/gisgkh',
  String sourceTitle = 'Минстрой, ГИС ЖКХ; обработка «Если быть точным»',
  String license = 'CC BY 4.0',
  String licenseUrl = 'https://creativecommons.org/licenses/by/4.0/',
}) => {
  'value': value,
  'confidence': 'source_reported',
  'verified': false,
  'precision': precision,
  'evidence': 'mytishchi_city_year_review',
  'source': {'url': url, 'title': sourceTitle, 'match': match,
    'license': license, 'license_url': licenseUrl},
};

Map<String, dynamic> date(String value, String link) => fact([
  source(value, 'exact building footprint', 'source_osm_start_date_literal',
    url: link, sourceTitle: title, license: 'ODbL',
    licenseUrl: 'https://opendatacommons.org/licenses/odbl/1-0/'),
]);

Map<String, dynamic> fact(List<Map<String, dynamic>> claims) => {
  'value': claims.first['value'], 'confidence': 'source_reported',
  'sources': claims,
};

HouseData fixture(String id, Map<String, dynamic> facts) => HouseData.fromJson({
  'city_id': 'msk', 'feature_id': id,
  'district_id': 'mytishchi',
  'building_facts': facts,
}, cityId: 'msk');

void main() {
  test('raw OSM dates remain cat-only and separate from the actual or possible construction year', () {
    for (final (id, rawDate, year, candidate) in [
      (knownId, '2020-01-15', '2020', null),
      (probableId, '2023-01-10', null, '2022'),
      (probableId, '2023-01-10', null, null),
    ]) {
      final raw = fixture(id, {
        'years': year == null ? {'confidence': 'unknown'} :
          fact([source(year, 'exact_address_geometry', 'source_building_year')]),
        milestone: date(rawDate, 'https://www.openstreetmap.org/relation/${id.split('-').last}'),
        if (candidate != null) 'year_candidate': fact([source(candidate, 'mytishchi_register_near', 'source_year_candidate')]),
      });
      final expanded = applyBuildingResearch(raw, null, raw.buildingFacts);
      final rows = buildingCardFacts(expanded, null);
      expect(rows.any((row) => row.field == milestone), false);
      final primary = rows.singleWhere((row) => row.field == 'years');
      expect(primaryYearText(primary), year ?? '');
      expect(SearchMissingFacts(rows, {}).yearUnknown, year == null);
      expect(SearchMissingFacts(rows, {}).unknown, isNot(contains(milestone)));
      expect(SearchMissingFacts(rows, {}).hidden, isNot(contains(milestone)));
      final evidence = buildingReliabilityFields(expanded, rows)
          .singleWhere((row) => row.field == milestone);
      expect(evidence.fact.value, rawDate);
      expect(evidence.note, contains('Не год постройки'));
      expect(evidence.fact.sources.single.url?.toString(),
          'https://www.openstreetmap.org/relation/${id.split('-').last}');
      expect(evidence.fact.sources.single.license, 'ODbL');
      expect(evidence.fact.confidence, BuildingFactConfidence.sourceReported);
      expect(evidence.fact.sources.single.verifiedClaim, false);

      for (final strict in [false, true]) {
        final hidden = filteredResearchFields(raw, raw.buildingFacts, strict: strict, balanced: !strict);
        expect(hidden, contains(milestone));
        final projected = applyBuildingResearch(raw, null, raw.buildingFacts, strict: strict, balanced: !strict);
        expect(projected.accuracy(milestone)?.value, isNull);
        expect(projected.accuracy(milestone)?.sources, isEmpty);
        final hiddenRow = buildingReliabilityFields(projected, buildingCardFacts(projected, null), filteredFields: hidden)
            .singleWhere((row) => row.field == milestone);
        expect(hiddenRow.filtered, true);
        expect(hiddenRow.fact.sources, isEmpty);
        expect(hiddenRow.fact.value, isNull);
        // Defensive render rule also removes raw cached sources before an
        // older server's partial hidden response can reach the shared cat.
        final staleRow = buildingReliabilityFields(raw, rows, filteredFields: {milestone})
            .singleWhere((row) => row.field == milestone);
        expect(staleRow.filtered, true);
        expect(staleRow.fact.value, isNull);
        expect(staleRow.fact.sources, isEmpty);
        final filtered = applyBuildingResearch(raw, null, {milestone: const BuildingFact()},
            strict: strict, balanced: !strict, serverFiltered: {milestone});
        expect(filtered.accuracy(milestone)?.value, isNull);
        final partial = applyBuildingResearch(raw, null, {}, strict: strict, balanced: !strict);
        expect(partial.accuracy(milestone)?.sources, isEmpty);
        expect(buildingCardFacts(projected, null).any((row) => row.field == milestone), false);
      }
      final serverOnly = applyBuildingResearch(raw, null, {}, serverFiltered: {milestone});
      expect(serverOnly.accuracy(milestone)?.value, isNull);
      final empty = fixture(id, {});
      expect(buildingReliabilityFields(empty, buildingCardFacts(empty, null))
          .any((row) => row.field == milestone), false);
    }
  });

  test('research answer parses contextual evidence but rejects it as a found or missing search target', () {
    for (final owner in [false, true]) {
      final answer = BuildingResearchAnswer.parse({
        'city': 'msk', 'id': knownId, 'status': 'partial',
        'search_available': owner, 'accuracy': 'expanded',
        'building_facts': {milestone: date('2020-01-15', osmUrl)},
        'found_fields': [milestone, 'address'],
        'missing_fields': [milestone, 'years'],
        'filtered_fields': [milestone],
      }, const BuildingResearchIdentity('msk', knownId));
      expect(answer?.facts[milestone]?.value, '2020-01-15');
      expect(answer?.found, ['address']);
      expect(answer?.missing, ['years']);
      expect(answer?.filtered, [milestone]);
    }
  });

  test('unaddressed and near register suggestions are expanded only and cannot override a known year', () {
    for (final match in ['mytishchi_register_unaddressed', 'mytishchi_register_near']) {
      final raw = fixture(unaddressedId, {
        'years': fact([source('2018', 'building_footprint', 'exact_year')]),
        'year_candidate': fact([source('2017', match, 'source_year_candidate')]),
      });
      final expanded = applyBuildingResearch(raw, null, raw.buildingFacts);
      final rows = buildingCardFacts(expanded, null);
      expect(primaryYearText(rows.singleWhere((r) => r.field == 'years')), '2018');
      expect(rows.singleWhere((r) => r.field == 'year_candidate').value, '2017');
      final balanced = applyBuildingResearch(raw, null, raw.buildingFacts, balanced: true);
      expect(balanced.accuracy('year_candidate')?.value, isNull);
      expect(primaryYearText(buildingCardFacts(balanced, null).singleWhere((r) => r.field == 'years')), '2018');
      final doubtfulMain = fixture(unaddressedId, {'years': fact([source('1974', match, 'source_building_year')])});
      expect(applyBuildingResearch(doubtfulMain, null, doubtfulMain.buildingFacts, balanced: true).year, isNull);
    }
  });

  for (final glass in [false, true]) {
    testWidgets('one cat reveals raw date and precise source in ${glass ? "glass" : "classic"}', (tester) async {
      final raw = fixture(knownId, {'years': {'confidence': 'unknown'}, milestone: date('2020-01-15', osmUrl)});
      final rows = buildingCardFacts(raw, null);
      await tester.pumpWidget(BlocProvider(create: (_) => AppearanceCubit(),
        child: MaterialApp(theme: glass ? glassThemeData(Brightness.light) : ThemeData.light(),
          home: Scaffold(body: Center(child: BuildingReliabilitySummary(
            fields: buildingReliabilityFields(raw, rows), mode: ResearchAccuracy.expanded,
          )))),
      ));
      expect(find.text('2020-01-15'), findsNothing);
      expect(find.byType(EvidenceCat), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('building-reliability-summary')));
      await tester.pumpAndSettle();
      final item = find.byKey(const ValueKey('reliability-field-osm_start_date_milestone'));
      await tester.ensureVisible(item);
      expect(find.text('2020-01-15'), findsOneWidget);
      expect(find.textContaining('Не год постройки: исходная дата'), findsOneWidget);
      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(find.textContaining('Область: исходная дата контура OpenStreetMap'), findsOneWidget);
      expect(find.textContaining('Точность: Исходная дата start_date из OpenStreetMap, не год постройки'), findsOneWidget);
      expect(find.textContaining('Сопоставление: Контур здания'), findsOneWidget);
      expect(find.textContaining('исторический факт не подтверждён независимо'), findsOneWidget);
      expect(find.text(title), findsWidgets);
      expect(find.textContaining('ODbL'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  for (final design in ['glass', 'classic']) {
    for (final owner in [false, true]) {
      testWidgets('actual shared $design ${owner ? "owner" : "guest"} card keeps OSM date only in cat through all modes', (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design, 'appearance.animations': false,
          'location.city': 'msk', 'location.research_accuracy': 'expanded',
          'account.session': owner ? 'fixture-owner' : 'fixture-guest',
        });
        final facts = <String, dynamic>{
          'years': fact([source('2020', 'exact_address_geometry', 'source_building_year')]),
          milestone: date('2020-01-15', osmUrl),
        };
        final house = <String, dynamic>{
          'city_id': 'msk', 'feature_id': knownId, 'district_id': 'mytishchi',
          'r_adress': '', 'building_facts': facts,
        };
        final requests = <http.Request>[];
        final address = gate.publicSite.replace(queryParameters: {'city': 'msk', 'building': knownId});
        await http.runWithClient(() async {
          final (account, policy) = await gate.mount(tester, address: address, design: design);
          await tester.pumpAndSettle();
          expect(policy.isOpen, owner);
          expect(policy.isGuest, !owner);
          final cardFinder = find.byType(BuildingCardFacts);
          expect(cardFinder, findsOneWidget);
          final cubit = tester.element(cardFinder).read<CityCubit>();
          void check(ResearchAccuracy mode) {
            final card = tester.widget<BuildingCardFacts>(cardFinder);
            expect(card.facts.any((f) => f.field == milestone), false);
            final evidence = tester.widget<BuildingReliabilitySummary>(
              find.byType(BuildingReliabilitySummary)).fields.singleWhere((f) => f.field == milestone);
            final expanded = mode == ResearchAccuracy.expanded;
            expect(evidence.filtered, !expanded);
            expect(evidence.fact.value, expanded ? '2020-01-15' : null);
            if (expanded) {
              expect(evidence.fact.sources.single.url?.toString(), osmUrl);
            } else {
              expect(evidence.fact.sources, isEmpty);
            }
            final main = card.facts.singleWhere((f) => f.field == 'years');
            expect(primaryYearText(main), mode == ResearchAccuracy.strict ? '' : '2020');
            expect(find.text('2020-01-15'), findsNothing);
            expect(find.byType(EvidenceCat), findsOneWidget);
          }
          check(ResearchAccuracy.expanded);
          for (final mode in [ResearchAccuracy.balanced, ResearchAccuracy.strict, ResearchAccuracy.expanded]) {
            await cubit.setResearchAccuracy(mode);
            await tester.pumpAndSettle();
            check(mode);
          }
          expect(requests.every((r) => r.method == 'GET'), true);
          expect(requests.where((r) => r.url.path == '/v1/feature/$knownId'), isNotEmpty);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          await account.close();
          OwnerAccessTransport.active = null;
        }, () => MockClient((r) async {
          requests.add(r);
          if (r.url.path == '/v1/auth') return catalog.jsonResponse({'providers': ['yandex'], 'guest_read_only': true});
          if (r.url.path == '/v1/auth/owner') return owner ? catalog.jsonResponse({'owner': true}) : http.Response('{}', 403);
          if (r.url.path == '/v1/cities') return catalog.jsonResponse(catalog.catalog());
          if (r.url.path == '/v1/city/houses') return catalog.jsonResponse({'houses': [], 'total': 0});
          if (r.url.path == '/v1/feature/$knownId') return catalog.jsonResponse({
            ...catalog.detail('msk'), 'id': knownId, 'name': '', 'address': '',
            'house': house, 'info': {}, 'site_info': {}, 'building_facts': facts, 'status': 'metadata_only',
          });
          if (r.url.path == '/v1/building-research/$knownId') {
            final mode = r.url.queryParameters['accuracy'];
            final expanded = mode == 'expanded';
            final strict = mode == 'strict';
            return catalog.jsonResponse({
              'city': 'msk', 'id': knownId, 'requested_id': knownId, 'status': 'partial',
              'accuracy': mode, 'search_available': false, 'entry_available': false,
              'reason': 'public_read_only',
              'building_facts': {
                'years': strict ? {'confidence': 'unknown'} : facts['years'],
                milestone: expanded ? facts[milestone] : {'confidence': 'unknown'},
              },
              'filtered_fields': [if (!expanded) milestone, if (strict) 'years'],
              'missing_fields': ['purpose'], 'found_fields': [if (!strict) 'years'],
            });
          }
          return http.Response('', 404);
        }));
      });
    }
  }

  testWidgets('shared card refreshes changed cat-only evidence even during active reading', (tester) async {
    final contact = ValueNotifier<bool>(true);
    addTearDown(contact.dispose);
    Widget card(HouseData house, {Set<String> filtered = const {}}) =>
      BlocProvider(create: (_) => AppearanceCubit(),
        child: MaterialApp(home: Scaffold(body: SingleChildScrollView(
          child: BuildingCardFacts(
            house: house, facts: buildingCardFacts(house, null),
            mode: ResearchAccuracy.expanded, filteredFields: filtered,
            stabilizeLateFacts: true, activeContact: contact,
            row: (_, fact) => Text(fact.value),
          ),
        ))),
      );
    final original = fixture(knownId, {'years': {'confidence': 'unknown'},
      milestone: date('2020-01-15', osmUrl)});
    await tester.pumpWidget(card(original));
    final summary = find.byType(BuildingReliabilitySummary);
    ReliabilityField evidence() => tester.widget<BuildingReliabilitySummary>(summary)
        .fields.singleWhere((row) => row.field == milestone);
    expect(evidence().fact.value, '2020-01-15');
    expect(find.text('2020-01-15'), findsNothing);
    final correction = fixture(knownId, {'years': {'confidence': 'unknown'},
      milestone: date('2020-01-16', osmUrl),
      // Simultaneously additive ordinary data must not delay a correction.
      'style': fact([source('Модернизм', 'exact_address_geometry', 'source_building_year')]),
    });
    await tester.pumpWidget(card(correction));
    await tester.pump();
    expect(evidence().fact.value, '2020-01-16');
    expect(find.text('2020-01-16'), findsNothing);
    await tester.pumpWidget(card(correction, filtered: {milestone}));
    await tester.pump();
    expect(evidence().filtered, true);
    expect(evidence().fact.value, isNull);
    expect(evidence().fact.sources, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('unaddressed citywide register does not pretend an exact address was confirmed', (tester) async {
    final claim = BuildingFact.fromJson(fact([
      source('1974', 'mytishchi_register_unaddressed', 'source_year_candidate'),
    ]));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => openFactEvidence(context, field: 'Возможный год постройки', fact: claim),
      child: const Text('Посмотреть источник'),
    )))));
    await tester.tap(find.text('Посмотреть источник'));
    await tester.pumpAndSettle();
    expect(find.textContaining('адрес контура не подтверждён'), findsOneWidget);
    expect(find.textContaining('Кандидат для проверки'), findsOneWidget);
  });
}
