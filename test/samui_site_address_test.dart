import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/api/owner_http.dart';
import 'owner_access_gate_test.dart' as gate;
import 'fixtures/samui_operator_site.dart';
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

  test('reviewed operator records have exact feature and source, not a building address', () {
    for (var i = 0; i < samuiOperatorSites.length; i++) {
      final site = samuiOperatorSites[i];
      final raw = HouseData.fromJson(operatorHouseJson(i), cityId: 'samui');
      final seed = HouseData.fromJson({...operatorHouseJson(i), 'site_info': null}, cityId: 'samui');
      final detail = FeatureDetail(operatorDetailJson(i, owner: true));
      final guest = FeatureDetail(operatorDetailJson(i, owner: false));
      expect(detail.siteInfo['address'], operatorClaim(i));
      expect(guest.siteInfo['address'], operatorClaim(i));
      for (final house in [raw, detail.displayHouse(seed), detail.asPublicRead().displayHouse(seed), guest.displayHouse(seed)]) {
        expect(house.address, isEmpty);
        expect(house.year, isEmpty);
        expect(house.name, 'Здание');
        expect(house.buildingFacts.containsKey('site_address'), isFalse);
        final row = buildingCardFacts(house, null).singleWhere((f) => f.field == 'site_address');
        expect(row.value, site.value);
        expect(row.title, 'Адрес места (не здания)');
        final source = row.accuracy!.sources.single;
        expect(source.url.toString(), site.url);
        expect(source.sourceId, site.sourceId);
        expect(source.evidence, 'reviewed_operator_site_address');
        expect(source.license, isNull);
        expect(source.licenseUrl, isNull);
        expect(row.accuracy!.displayConfidence, BuildingFactConfidence.sourceReported);
        expect(SearchMissingFacts([row], {}).nothingKnown, isTrue);
        for (final strict in [true, false]) {
          final filtered = filteredResearchFields(house, {}, strict: strict, balanced: !strict);
          final projected = applyBuildingResearch(house, null, {}, strict: strict, balanced: !strict);
          expect(projected.fact('site_address'), isNull);
          expect(projected.address, isEmpty);
          expect(buildingCardFacts(projected,null).any((f) => f.field == 'site_address'), isFalse);
          expect(filtered, contains('site_address'));
          final hidden = buildingReliabilityFields(projected, buildingCardFacts(projected,null),
              filteredFields: filtered).singleWhere((f) => f.field == 'site_address');
          expect(hidden.fact.sources, isEmpty);
          expect(hidden.fact.value, isNull);
        }
        expect(applyBuildingResearch(house, null, {}).fact('site_address')!.value, site.value);
      }
    }
  });

  test('new hypothetical backend-reviewed operator record needs no client allowlist', () {
    // Synthetic example only, never imported to the database or claimed real.
    const newId = 'samui-osm-relation-991234567';
    final observation = operatorClaim(0,
      overrides: {'value': 'Fixture hotel · 1 Example Road', 'checked_at': '2027-02-01'},
      sourceOverrides: {'url': 'https://hotel.example.org/contact?lang=en',
        'title': 'Fixture hotel — официальный сайт', 'source_id': 'fixture-hotel-contact',
        'match': 'operator_osm_named_footprint', 'snapshot': '2027-01-31'});
    final json = {...operatorHouseJson(0, claim: observation), 'feature_id': newId};
    final house = HouseData.fromJson(json, cityId: 'samui');
    expect(house.address, isEmpty);
    expect(house.year, isEmpty);
    expect(house.name, 'Здание');
    final row = buildingCardFacts(house, null).singleWhere((f) => f.field == 'site_address');
    expect(row.value, 'Fixture hotel · 1 Example Road');
    expect(row.accuracy!.sources.single.url.toString(), 'https://hotel.example.org/contact?lang=en');
    expect(row.accuracy!.sources.single.evidence, 'reviewed_operator_site_address');
    expect(SearchMissingFacts([row], {}).nothingKnown, isTrue);
    for (final strict in [true, false]) {
      final projected = applyBuildingResearch(house, null, {}, strict: strict, balanced: !strict);
      expect(projected.fact('site_address'), isNull);
      expect(projected.address, isEmpty);
    }
    expect(FeatureDetail({'city': 'samui', 'id': newId, 'site_scope': 'site',
      'site_info': {'address': observation}}).displayHouse(house).fact('site_address')!.value, row.value);
    expect(FeatureDetail({'city': 'samui', 'id': newId, 'site_scope': 'site',
      'house': json}).house!.fact('site_address')!.value, row.value);
    final defaultPort = operatorClaim(0, sourceOverrides: {'url': 'https://hotel.example.org:443/contact'});
    expect(HouseData.fromJson({...json, 'site_info': {'address': defaultPort}}, cityId: 'samui').fact('site_address'), isNotNull);

  });

  test('operator evidence rejects malformed or unapproved typed claims and scopes', () {
    final invalid = [
      operatorClaim(0, overrides: {'confidence': 'verified'}),
      operatorClaim(0, overrides: {'confidence': 'ai_found'}),
      operatorClaim(0, overrides: {'verified': true}),
      operatorClaim(0, overrides: {'verified': null}),
      operatorClaim(0, overrides: {'checked_at': null}),
      operatorClaim(0, overrides: {'checked_at': '2027-02-30'}),
      operatorClaim(0, overrides: {'precision': 'exact'}),
      operatorClaim(0, overrides: {'value': ' '}),
      operatorClaim(0, overrides: {'value': null}),
      operatorClaim(0, overrides: {'value': String.fromCharCode(1)}),
      operatorClaim(0, overrides: {'source': null}),
      operatorClaim(0, overrides: {'evidence': 'source_dataset'}),
      operatorClaim(0, overrides: {'evidence': 'ai_found'}),
      operatorClaim(0, sourceOverrides: {'title': ' '}),
      operatorClaim(0, sourceOverrides: {'source_id': null}),
      operatorClaim(0, sourceOverrides: {'source_id': 'bad id'}),
      operatorClaim(0, sourceOverrides: {'match': 'unknown'}),
      operatorClaim(0, sourceOverrides: {'snapshot': ''}),
      operatorClaim(0, sourceOverrides: {'snapshot': '2027-02-30'}),
      operatorClaim(0, sourceOverrides: {'license': 'CC BY 4.0'}),
      operatorClaim(0, sourceOverrides: {'license_url': 'https://example.org/'}),
      for (final url in [null, '', 'http://www.example.org/', 'javascript:alert(1)',
          'https:///contact', 'https://user:password@hotel.example.org/',
          'https://@hotel.example.org/', 'https://hotel.example.org:8080/',
          'https://localhost/', 'https://hotel.local/', 'https://127.0.0.1/',
          'https://[::1]/', 'https://hotel.example.org/has space',
          'https://hotel.example.org:invalid/', 'https://-bad.example.org/', 'https://hotel.example.org/${String.fromCharCode(92)}contact'])
        operatorClaim(0, sourceOverrides: {'url': url}),
    ];
    for (final claim in invalid) {
      expect(HouseData.fromJson(operatorHouseJson(0, claim: claim), cityId: 'samui').fact('site_address'), isNull, reason: '$claim');
    }
    final raw = operatorHouseJson(0);
    for (final scope in [null, 'building', 'organization']) {
      expect(HouseData.fromJson({...raw, 'site_scope': scope}, cityId: 'samui').fact('site_address'), isNull);
      final d = FeatureDetail({'city': 'samui', 'id': samuiOperatorSites[0].id,
        'site_scope': scope, 'house': raw});
      expect(d.house!.fact('site_address'), isNull);
      expect(d.displayHouse(HouseData.fromJson(raw, cityId: 'samui')).fact('site_address'), isNull);
    }
    for (final wrongId in ['samui-osm-way-0', 'samui-osm-way-01', 'samui-osm-node-1', 'msk-osm-way-1']) {
      expect(HouseData.fromJson({...raw, 'feature_id': wrongId}, cityId: 'samui').fact('site_address'), isNull);
    }
    expect(HouseData.fromJson(raw, cityId: 'msk').fact('site_address'), isNull);
    expect(HouseData.fromJson({...raw, 'site_info': null,
      'research_info': {'site_address': operatorClaim(0)}}, cityId: 'samui').fact('site_address'), isNull);
  });

  testWidgets('each approved operator explains match and no GERS or licence claim', (tester) async {
    for (var i = 0; i < samuiOperatorSites.length; i++) {
      final site = samuiOperatorSites[i];
      final house = HouseData.fromJson(operatorHouseJson(i), cityId: 'samui');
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
      expect(find.text('${site.name} — официальный сайт'), findsWidgets);
      expect(find.textContaining(site.matchLabel), findsOneWidget);
      expect(find.textContaining('Адрес с официального сайта оператора'), findsOneWidget);
      expect(find.textContaining('GERS:'), findsNothing);
      expect(find.textContaining('публичное место или территория, не отдельное здание'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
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
      for (final operator in [false, true]) {
      testWidgets('actual $design ${owner ? 'owner' : 'guest'} Samui ${operator ? 'operator' : 'Overture'} card toggles probable address locally', (tester) async {
        final id = operator ? samuiOperatorSites[0].id : 'samui-osm-way-528664033';
        final expectedValue = operator ? samuiOperatorSites[0].value : value;
        final expectedSource = operator ? samuiOperatorSites[0].sourceId : gers;
        final house = operator ? operatorHouseJson(0, owner: owner) : houseJson();
        final sourceClaim = operator ? operatorClaim(0) : claim();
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
            expect(card().facts.singleWhere((f) => f.field == 'site_address').value, expectedValue);
            expect(field().fact.sources.single.sourceId, expectedSource);
            expect(find.byType(EvidenceCat), findsOneWidget);
          }
          expanded();
          final row = find.textContaining('Адрес места (не здания)');
          await tester.ensureVisible(row.first);
          expect(row, findsWidgets);
          expect(find.text(expectedValue), findsWidgets);
          await cubit.setResearchAccuracy(ResearchAccuracy.balanced);
          await tester.pumpAndSettle();
          expect(card().facts.any((f) => f.field == 'site_address'), isFalse);
          expect(field().filtered, isTrue);
          expect(field().fact.sources, isEmpty);
          expect(find.text(expectedValue), findsNothing);
          await cubit.setResearchAccuracy(ResearchAccuracy.strict);
          await tester.pumpAndSettle();
          expect(card().house.address, isEmpty);
          expect(card().facts.any((f) => f.field == 'site_address'), isFalse);
          expect(field().filtered, isTrue);
          expect(field().fact.value, isNull);
          expect(field().fact.sources, isEmpty);
          expect(find.text(expectedValue), findsNothing);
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
          if (r.url.path == '/v1/feature/$id' && operator) return fixture.jsonResponse(operatorDetailJson(0, owner: owner));
          if (r.url.path == '/v1/feature/$id') return fixture.jsonResponse({
            ...fixture.detail('samui'), 'id': id, 'name': '', 'address': '',
            'house': house, 'info': {}, 'site_scope': 'site', 'site_info': {'address': sourceClaim},
            'building_facts': house['building_facts'], 'status': 'metadata_only',
          });
          if (r.url.path == '/v1/building-research/$id') return fixture.jsonResponse({
            'city': 'samui', 'id': id, 'requested_id': id, 'status': 'partial',
            'accuracy': r.url.queryParameters['accuracy'], 'reason': 'public_read_only',
            'building_facts': house['building_facts'], 'filtered_fields': [], 'missing_fields': [],
          });
          return http.Response('', 404);
        }));
      });
      }
    }
  }

}
