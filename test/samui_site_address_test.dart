import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/api/owner_http.dart';
import 'owner_access_gate_test.dart' as gate;
import 'metropolises_test.dart' as fixture;
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/building_fact.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/house/house_data.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/building_reliability.dart';
import 'package:steriaf/ui/widgets/building_search_result.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';

const id = 'samui-osm-way-528664033';
const gers = 'b745aeba-a4b2-40df-9998-038a1b9b85cb';
const value = 'Tops Daily · เลขที่ 51/5 หมู่ที่ 2 ตำบลมะเร็ต อำเภอเกาะสมุย สุราษฎร์ธานี 84310';
Map<String,dynamic> claim({Map<String,dynamic> overrides = const {}, Map<String,dynamic> sourceOverrides = const {}}) => {
  'value': value, 'confidence': 'source_reported', 'verified': false,
  'evidence': 'source_dataset', 'precision': 'associated_site_address',
  'source': {
    'url': 'https://docs.overturemaps.org/blog/2026/12/16/release-notes/',
    'title': 'Overture Maps Places', 'source_id': gers,
    'license': 'CDLA-Permissive-2.0', 'license_url': 'https://cdla.dev/permissive-2-0/',
    'snapshot': '2026-12-16', 'match': 'osm_poi_same_name_inside',
    ...sourceOverrides,
  },
  ...overrides,
};
Map<String,dynamic> houseJson({Map<String,dynamic>? address}) => {
  'city_id': 'samui', 'feature_id': id, 'r_adress': '',
  'building_facts': {'address': {'confidence': 'unknown'}},
  'site_info': {'address': address ?? claim()},
};
void main() {
  test('place address is separate from a building address and only expanded', () {
    final raw = HouseData.fromJson(houseJson(), cityId: 'samui');
    expect(raw.address, isEmpty);
    expect(raw.buildingFacts.containsKey('site_address'), isFalse);
    final expanded = applyBuildingResearch(raw, null, {});
    final facts = buildingCardFacts(expanded, null);
    final row = facts.singleWhere((f) => f.field == 'site_address');
    expect(row.title, 'Адрес места (не здания)');
    expect(row.value, value);
    expect(row.accuracy!.displayConfidence, BuildingFactConfidence.sourceReported);
    expect(row.accuracy!.sources.single.sourceId, gers);
    expect(SearchMissingFacts([row], {}).nothingKnown, isTrue);
    for (final strict in [true, false]) {
      final hidden = filteredResearchFields(raw, {}, strict: strict, balanced: !strict);
      expect(hidden, contains('site_address'));
      final projected = applyBuildingResearch(raw, null, {}, strict: strict, balanced: !strict);
      expect(projected.fact('site_address'), isNull);
      expect(projected.address, isEmpty);
      final rows = buildingCardFacts(projected, null);
      expect(rows.any((f) => f.field == 'site_address'), isFalse);
      final hiddenField = buildingReliabilityFields(projected, rows, filteredFields: hidden)
          .singleWhere((f) => f.field == 'site_address');
      expect(hiddenField.filtered, isTrue);
      expect(hiddenField.fact.value, isNull);
      expect(hiddenField.fact.sources, isEmpty);
    }
    expect(applyBuildingResearch(raw, null, {}).fact('site_address')!.value, value);
  });

  test('unknown or forged claims cannot become a display-only place', () {
    for (final data in [
      claim(sourceOverrides: {'url': 'https://example.org'}),
      claim(sourceOverrides: {'source_id': 'unknown'}),
      claim(sourceOverrides: {'match': 'unknown'}),
      claim(sourceOverrides: {'license_url': 'https://example.org'}),
      claim(sourceOverrides: {'snapshot': '2027-01-01'}),
      claim(overrides: {'verified': true}),
      claim(overrides: {'confidence': 'verified'}),
      claim(overrides: {'evidence': 'unknown'}),
      claim(overrides: {'value': ' '}),
      claim(overrides: {'precision': 'exact'}),
    ]) {
      expect(HouseData.fromJson(houseJson(address: data), cityId: 'samui').fact('site_address'), isNull);
    }
    expect(HouseData.fromJson({...houseJson(), 'feature_id': 'msk-osm-way-1'}, cityId: 'samui').fact('site_address'), isNull);
    expect(HouseData.fromJson(houseJson(), cityId: 'msk').fact('site_address'), isNull);
    expect(HouseData.fromJson({...houseJson(), 'site_info': null,
      'research_info': {'site_address': claim()}}, cityId: 'samui').fact('site_address'), isNull);
  });

  test('owner and guest detail carry exact site evidence, mismatched identity does not', () {
    final seed = HouseData.fromJson({...houseJson(), 'site_info': null}, cityId: 'samui');
    final detail = FeatureDetail({'city': 'samui', 'id': id, 'status': 'metadata_only',
      'site_info': {'address': claim()}, 'house': houseJson()});
    for (final response in [detail, detail.asPublicRead(),
      FeatureDetail({'city': 'samui', 'id': id, 'site_info': {'address': claim()}})]) {
      final displayed = response.displayHouse(seed);
      expect(displayed.address, isEmpty);
      expect(displayed.fact('site_address')!.value, value);
    }
    expect(FeatureDetail({'city': 'samui', 'id': 'samui-osm-way-1',
      'site_info': {'address': claim()}}).displayHouse(seed).fact('site_address'), isNull);
  });

  testWidgets('one reliability cat explains the site scope and provenance', (tester) async {
    final house = HouseData.fromJson(houseJson(), cityId: 'samui');
    final fields = buildingReliabilityFields(house, buildingCardFacts(house, null));
    await tester.pumpWidget(BlocProvider(create: (_) => AppearanceCubit(),
      child: MaterialApp(home: Scaffold(body: Center(child:
        BuildingReliabilitySummary(fields: fields, mode: ResearchAccuracy.expanded))))));
    expect(find.byType(EvidenceCat), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('building-reliability-summary')));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('reliability-field-site_address'));
    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(find.textContaining('публичное место или территория, не отдельное здание'), findsOneWidget);
    expect(find.text('Overture Maps Places'), findsWidgets);
    expect(find.text('GERS: $gers'), findsOneWidget);
    expect(find.textContaining('адрес здания не установлен'), findsOneWidget);
    expect(find.textContaining('Совпадение названия публичного места и точки внутри контура'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('all four reviewed address match methods explain the same place-only scope', (tester) async {
    for (final (match, label) in const [
      ('same_name_inside', 'Совпадение названия и точки внутри контура'),
      ('same_name_near', 'Совпадение названия, точка рядом с контуром'),
      ('osm_poi_same_name_inside', 'Совпадение названия публичного места и точки внутри контура'),
      ('osm_poi_same_name_near', 'Совпадение названия публичного места, точка рядом с контуром'),
    ]) {
      final house = HouseData.fromJson(houseJson(address: claim(sourceOverrides: {'match': match})), cityId: 'samui');
      final fact = buildingCardFacts(house, null).singleWhere((f) => f.field == 'site_address').accuracy!;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () => openFactEvidence(context, field: 'Адрес места (не здания)', fact: fact),
        child: const Text('Источник адреса места'),
      )))));
      await tester.tap(find.text('Источник адреса места'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Сопоставление: $label'), findsOneWidget);
      expect(find.textContaining('публичное место или территория, не отдельное здание'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
  for (final design in ['glass', 'classic']) {
    for (final owner in [true, false]) {
      testWidgets('actual $design ${owner ? 'owner' : 'guest'} Samui card toggles probable address locally', (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design, 'appearance.animations': false,
          'location.city': 'samui', 'location.research_accuracy': 'expanded',
          'account.session': owner ? 'fixture-owner' : 'fixture-guest',
        });
        final requests = <http.Request>[];
        final address = gate.publicSite.replace(queryParameters: {'city': 'samui', 'building': id});
        await http.runWithClient(() async {
          final (account, policy) = await gate.mount(tester, address: address, design: design);
          await tester.pumpAndSettle();
          expect(policy.isOpen, owner);
          expect(policy.isGuest, !owner);
          final cardFinder = find.byType(BuildingCardFacts);
          expect(cardFinder, findsOneWidget);
          final cubit = tester.element(cardFinder).read<CityCubit>();
          BuildingCardFacts card() => tester.widget<BuildingCardFacts>(cardFinder);
          ReliabilityField field() => tester.widget<BuildingReliabilitySummary>(
            find.byType(BuildingReliabilitySummary)).fields.singleWhere((f) => f.field == 'site_address');
          void expanded() {
            expect(card().house.address, isEmpty);
            expect(card().facts.singleWhere((f) => f.field == 'site_address').value, value);
            expect(field().fact.sources.single.sourceId, gers);
            expect(find.byType(EvidenceCat), findsOneWidget);
          }
          expanded();
          final row = find.textContaining('Адрес места (не здания)');
          await tester.ensureVisible(row.first);
          expect(row, findsWidgets);
          expect(find.text(value), findsWidgets);
          await cubit.setResearchAccuracy(ResearchAccuracy.balanced);
          await tester.pumpAndSettle();
          expect(card().facts.any((f) => f.field == 'site_address'), isFalse);
          expect(field().filtered, isTrue);
          expect(field().fact.sources, isEmpty);
          expect(find.text(value), findsNothing);
          await cubit.setResearchAccuracy(ResearchAccuracy.strict);
          await tester.pumpAndSettle();
          expect(card().house.address, isEmpty);
          expect(card().facts.any((f) => f.field == 'site_address'), isFalse);
          expect(field().filtered, isTrue);
          expect(field().fact.value, isNull);
          expect(field().fact.sources, isEmpty);
          expect(find.text(value), findsNothing);
          await cubit.setResearchAccuracy(ResearchAccuracy.expanded);
          await tester.pumpAndSettle();
          expanded();
          expect(requests.every((r) => r.method == 'GET'), isTrue);
          expect(requests.where((r) => r.url.path == '/v1/feature/$id'), isNotEmpty);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          await account.close();
          OwnerAccessTransport.active = null;
        }, () => MockClient((r) async {
          requests.add(r);
          if (r.url.path == '/v1/auth') return fixture.jsonResponse({'providers': ['yandex'], 'guest_read_only': true});
          if (r.url.path == '/v1/auth/owner') return owner ? fixture.jsonResponse({'owner': true}) : http.Response('{}', 403);
          if (r.url.path == '/v1/cities') return fixture.jsonResponse(fixture.catalog());
          if (r.url.path == '/v1/city/houses') return fixture.jsonResponse({'houses': [], 'total': 0});
          if (r.url.path == '/v1/feature/$id') return fixture.jsonResponse({
            ...fixture.detail('samui'), 'id': id, 'name': '', 'address': '',
            'house': houseJson(), 'info': {}, 'site_scope': 'site', 'site_info': {'address': claim()},
            'building_facts': houseJson()['building_facts'], 'status': 'metadata_only',
          });
          if (r.url.path == '/v1/building-research/$id') return fixture.jsonResponse({
            'city': 'samui', 'id': id, 'requested_id': id, 'status': 'partial',
            'accuracy': r.url.queryParameters['accuracy'], 'reason': 'public_read_only',
            'building_facts': houseJson()['building_facts'], 'filtered_fields': [], 'missing_fields': [],
          });
          return http.Response('', 404);
        }));
      });
    }
  }

}
