import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/widgets/building_reliability.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';
import 'package:steriaf/ui/widgets/unified_building_research.dart';

import 'city_photo_parity_test.dart' as photo;
import 'building_detail_navigation.dart';
import 'launch.dart';
import 'metropolises_test.dart' as fixture;
import 'nyc_manhattan_test.dart' as nyc;

Map<String, dynamic> _missingPurpose(String city, {bool withPhoto = false}) {
  final raw = Map<String, dynamic>.of(photo.house(city, photo: withPhoto));
  raw.remove('purpose');
  if (raw['research_info'] is Map) {
    final info = Map<String, dynamic>.from(raw['research_info'] as Map);
    info.remove('purpose');
    info.remove('original_purpose');
    raw['research_info'] = info;
  }
  return raw;
}

const _spbId = '46c21a0ced64be76';
const _spb = HouseData(
  name: 'Дом из каталога',
  address: 'Новая улица, 1',
  purposeUrl: '/v1/purpose/$_spbId',
  legacyId: _spbId,
  lat: 59.934087,
  lon: 30.306124,
);

Map<String, dynamic> catalog() => {
  'cities': [
    for (final city in photo.catalog()['cities'])
      {
        ...city as Map,
        'building_research_enabled': true,
        'purpose_search_enabled': true,
      },
    {...nyc.nyc, 'building_research_enabled': true},
  ],
};

Map<String, dynamic> _fact(String value, String confidence) => {
  'value': value,
  'confidence': confidence,
  'sources': [
    {
      'value': value,
      'confidence': confidence,
      'source': {'title': 'Архив', 'url': 'https://example.org/record'},
    },
  ],
};

Map<String, dynamic> answer(
  String city,
  String id,
  String status, {
  bool available = false,
  String? reason,
  String? stage,
  bool job = false,
  bool facts = false,
}) => {
  'city': city,
  'id': id,
  'requested_id': id,
  'status': status,
  'stage': stage ?? '',
  'search_available': available,
  if (reason != null) 'reason': reason,
  if (job) 'job_id': 'test-job',
  'building_facts': {if (facts) 'purpose': _fact(city == 'nyc' ? 'Офисы' : 'Музей', 'ai_found')},
  'found_fields': [if (facts) 'purpose'],
  'missing_fields': [if (city != 'nyc' || !facts) 'years'],
  'quota': {'remaining': 3, 'global_remaining': 10},
};

Future<void> _open(WidgetTester tester, String city, String design, {bool supplement = false}) async {
  if (city == 'spb') {
    final context = tester.element(find.byType(Scaffold).first);
    if (design == 'glass') {
      GlassHousePage.open(context, _spb);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const HousePage(houseData: _spb, allowEntry: true)),
      );
    }
  } else {
    await tester.tap(find.text(city == 'nyc' ? nyc.title(nyc.empire) : 'Parity $city').first);
  }
  await tester.pumpAndSettle();
  if (supplement) await openBuildingSupplement(tester);
}

void main() {
  test('stable ID and exact response identity; no cross-city facts', () {
    expect(BuildingResearchIdentity.of(_spb)?.id, _spbId);
    final ambiguous = featuredHouses.singleWhere(
      (house) => house.name == 'Особняк Кшесинской',
    );
    expect(ambiguous.legacyIdentityAmbiguous, isTrue);
    expect(ambiguous.illustration, '/v1/illustration/7c19c1d24049c0c2?v=2');
    expect(BuildingResearchIdentity.of(ambiguous), isNull);
    expect(BuildingResearchIdentity.of(const HouseData(
      name: 'Unknown seed', address: 'Ambiguous address',
      purposeUrl: '/v1/purpose/7c19c1d24049c0c2',
      illustration: '/v1/illustration/7c19c1d24049c0c2?v=2',
    )), isNull);
    expect(featuredHouses.where((house) => BuildingResearchIdentity.of(house) != null).length, 19);
    final exact = HouseData.fromJson({
      'city_id': 'spb',
      'r_name': 'Exact raw record',
      'r_adress': 'Exact raw numbered address',
      'lat': 59.94,
      'lon': 30.3,
      'illustration': '/v1/illustration/7c19c1d24049c0c2?v=2',
      'building_facts': {'address': _fact('Canonical display address', 'source_reported')},
    });
    expect(exact.address, 'Canonical display address');
    expect(BuildingResearchIdentity.of(exact)?.id,
        legacyBuildingId('Exact raw numbered address', 59.94, 30.3));
    expect(BuildingResearchIdentity.of(exact)?.id, isNot('7c19c1d24049c0c2'));
    final noCoords = HouseData.fromJson({
      'city_id': 'spb',
      'r_adress': 'Potentially ambiguous address',
    });
    expect(BuildingResearchIdentity.of(noCoords), isNull);

    final imported = HouseData.fromJson(nyc.house(nyc.empire), cityId: 'nyc');
    expect(BuildingResearchIdentity.of(imported)?.id, nyc.empire);
    expect(BuildingResearchIdentity.of(const HouseData(
      cityId: 'nyc', featureId: 'nyc-osm-way-42', name: 'Faulty', address: 'Faulty',
    )), isNull);
    final preserved = applyBuildingResearch(imported, imported.purpose, {
      'years': const BuildingFact(),
      'architect': const BuildingFact(value: 'Unverified substitute',
          confidence: BuildingFactConfidence.aiFound),
    });
    expect(preserved.year, imported.year);
    expect(preserved.architect, imported.architect);
    expect(preserved.architectOrBuilder, isTrue);

    const identity = BuildingResearchIdentity('msk', 'msk-osm-way-42');
    expect(
      BuildingResearchAnswer.parse(
        answer('samui', identity.id, 'partial'),
        identity,
      ),
      isNull,
    );
    expect(
      BuildingResearchAnswer.parse(
        answer(identity.city, 'msk-osm-way-43', 'partial'),
        identity,
      ),
      isNull,
    );
    expect(
      BuildingResearchAnswer.parse({
        ...answer(identity.city, identity.id, 'partial'),
        'id': 'canonical-id',
      }, identity),
      isNotNull,
    );
    final parsed = BuildingResearchAnswer.parse(
      answer(identity.city, identity.id, 'partial', facts: true),
      identity,
    )!;
    final seed = HouseData.fromJson(
      _missingPurpose('msk', withPhoto: true),
      cityId: 'msk',
    );
    final updated = applyBuildingResearch(seed, seed.purpose, parsed.facts);
    expect(updated.featureId, seed.featureId);
    expect(updated.photo, same(seed.photo));
    expect(updated.illustration, seed.illustration);
    expect(updated.purpose?.now, 'Музей');
    expect(
      updated.accuracy('purpose')?.confidence,
      BuildingFactConfidence.aiFound,
    );
  });

  test('strict projection hides unverified stored claims but preserves identity and photo', () {
    final seed = HouseData.fromJson({
      ...photo.house('msk', photo: true),
      'building_facts': {
        'name': _fact('Точный дом', 'source_reported'),
        'address': _fact('Точный адрес', 'map_derived'),
        'years': _fact('1900', 'source_reported'),
        'purpose': _fact('Кафе из поиска', 'ai_found'),
      },
    }, cityId: 'msk');
    final incoming = BuildingFact.parseMap({
      'style': _fact('Найденный стиль', 'ai_found'),
      'architect': _fact('Проверенный архитектор', 'verified'),
    });
    final hidden = strictFilteredResearchFields(seed, incoming);
    expect(hidden, {'years','purpose', 'style'});
    final projected = applyBuildingResearch(seed, seed.purpose, incoming, strict: true);
    expect(projected.name, seed.name);
    expect(projected.address, seed.address);
    expect(projected.featureId, seed.featureId);
    expect(projected.photo, same(seed.photo));
    expect(projected.year, isNull);
    expect(projected.accuracy('years')?.confidence, BuildingFactConfidence.unknown);
    expect(projected.purpose?.now, isEmpty);
    expect(projected.style ?? '', isEmpty);
    expect(projected.architect, 'Проверенный архитектор');
    expect(projected.accuracy('purpose')?.sources, isEmpty);
    expect(projected.accuracy('style')?.sources, isEmpty);
    final expanded = applyBuildingResearch(seed, seed.purpose, incoming);
    expect(expanded.purpose?.now, 'Кафе из поиска');
    expect(expanded.style, 'Найденный стиль');
    expect(expanded.accuracy('style')?.confidence, BuildingFactConfidence.aiFound);
    final qualified = BuildingFact(
      value: 'начало XX века', confidence: BuildingFactConfidence.aiFound,
      sources: [const BuildingFactSource(value: 'начало XX века',
          confidence: BuildingFactConfidence.aiFound,
          precision: 'source_qualified_period')],
    );
    final literal = BuildingFact(
      value: 'редкая формулировка', confidence: BuildingFactConfidence.aiFound,
      sources: [const BuildingFactSource(value: 'редкая формулировка',
          confidence: BuildingFactConfidence.aiFound,
          precision: 'source_expanded_literal')],
    );
    final balanced = applyBuildingResearch(seed, seed.purpose,
        {'style': literal, 'original_purpose': qualified}, balanced: true);
    expect(balanced.style ?? '', isEmpty);
    expect(balanced.purpose?.was, isEmpty);
    expect(balanced.purpose?.now, 'Кафе из поиска');
    expect(balanced.year, '1900');
    expect(filteredResearchFields(seed,
        {'style': literal, 'original_purpose': qualified}, balanced: true),
        {'style', 'original_purpose'});
    // Even an old cached response without expanded-only precision cannot
    // resurrect a field the current server explicitly says it has filtered.
    final authoritative = applyBuildingResearch(seed, seed.purpose, const {},
        balanced: true, serverFiltered: {'purpose'});
    expect(authoritative.purpose?.now, isEmpty);
    expect(authoritative.year, '1900');
    expect(authoritative.accuracy('purpose')?.sources, isEmpty);
    const identity = BuildingResearchIdentity('msk', 'msk-osm-way-42');
    expect(BuildingResearchAnswer.parse({
      ...answer(identity.city, identity.id, 'partial'),
      'accuracy': 'expanded',
      'filtered_fields': ['style'],
    }, identity, expectedAccuracy: 'strict'), isNull);
  });

  test('strict verified-only projection retains verified alternatives and never resurrects old raw literals', () {
    const v=BuildingFactConfidence.verified, r=BuildingFactConfidence.sourceReported,
      ai=BuildingFactConfidence.aiFound, map=BuildingFactConfidence.mapDerived;
    final verified=BuildingFactSource(value:'1902',confidence:v,title:'Verified archive',url:Uri.parse('https://example.org/archive'));
    final other=BuildingFactSource(value:'1910',confidence:v,title:'Second verified archive',url:Uri.parse('https://example.org/second'));
    const unverified=BuildingFactSource(value:'1900',confidence:r,title:'Unverified source');
    const aiSource=BuildingFactSource(value:'2000',confidence:ai,title:'AI source');
    final prioritized=BuildingFact(value:'1902',confidence:v,conflict:true,sources:[verified,unverified,aiSource]);
    final strictPrimary=projectResearchMode(prioritized,strict:true);
    expect(strictPrimary.value,'1902');expect(strictPrimary.conflict,isFalse);
    expect(strictPrimary.sources,[verified]);
    final two=projectResearchMode(BuildingFact(confidence:BuildingFactConfidence.conflict,
      conflict:true,sources:[verified,other,unverified]),strict:true);
    expect(two.conflict,isTrue);expect(two.value,isNull);expect(two.sources,[verified,other]);
    final one=projectResearchMode(BuildingFact(confidence:BuildingFactConfidence.conflict,
      conflict:true,sources:[verified,unverified]),strict:true);
    expect(one.value,'1902');expect(one.confidence,v);expect(one.conflict,isFalse);
    final none=projectResearchMode(const BuildingFact(confidence:BuildingFactConfidence.conflict,
      conflict:true,sources:[unverified,aiSource]),strict:true);
    expect(none.confidence,BuildingFactConfidence.unknown);expect(none.sources,isEmpty);
    expect(projectResearchMode(const BuildingFact(value:'1920',confidence:map),strict:true).value,isNull);
    final legacy=HouseData(name:'Exact identity',address:'Known address',year:'1877',
      architect:'Legacy architect',style:'Legacy style',
      purpose:HousePurpose(now:'Legacy purpose',was:'Verified use',hasCanonicalFacts:true,
        buildingFacts:{'purpose':BuildingFact(value:'Legacy purpose',confidence:r),
          'original_purpose':BuildingFact(value:'Verified use',confidence:v,sources:[BuildingFactSource(value:'Verified use',confidence:v,url:Uri.parse('https://example.org/use'))])}));
    final hidden=applyBuildingResearch(legacy,legacy.purpose,const {},strict:true);
    expect(hidden.name,legacy.name);expect(hidden.address,legacy.address);
    expect(hidden.year,isNull);expect(hidden.architect,isNull);expect(hidden.style,isNull);
    expect(hidden.purpose?.now,isEmpty);expect(hidden.purpose?.was,'Verified use');
    expect(hidden.accuracy('original_purpose')?.confidence,v);
    final registry=applyBuildingResearch(HouseData(name:'Registry',address:'Exact',
      hasCanonicalFacts:true,buildingFacts:{'floors':BuildingFact(value:'5',confidence:r),
        'series':BuildingFact(value:'I-123',confidence:v,sources:[BuildingFactSource(value:'I-123',confidence:v,url:Uri.parse('https://example.org/series'))])}),null,const {},strict:true);
    expect(registry.accuracy('floors')?.value,isNull);
    expect(registry.accuracy('series')?.value,'I-123');
    expect(projectResearchMode(prioritized),same(prioritized)); // expanded unchanged
  });

  test('strict requires exact verified citation and accepts authoritative filtered tombstone',(){
    final valid=BuildingFact.fromJson(_fact('1902','verified'));
    expect(projectResearchMode(valid,strict:true).value,'1902');
    final unsupported=[
      const BuildingFact(value:'1902',confidence:BuildingFactConfidence.verified),
      BuildingFact.fromJson({'value':'1902','confidence':'verified','sources':[{'value':'1902','confidence':'verified','verified':false,'source':{'url':'https://example.org/year'}}]}),
      BuildingFact.fromJson({'value':'1902','confidence':'verified','sources':[{'value':'1902','confidence':'verified','source':{'title':'no URL'}}]}),
      BuildingFact.fromJson({'value':'1902','confidence':'verified','sources':[{'value':'1902','confidence':'verified','source':{'url':'http://example.org/year'}}]}),
      BuildingFact.fromJson({'value':'1902','confidence':'verified','sources':[{'value':'1902','confidence':'verified','source':{'url':'https://127.0.0.1/year'}}]}),
    ];
    for(final fact in unsupported){
      expect(projectResearchMode(fact,strict:true).value,isNull);
      expect(projectResearchMode(fact),same(fact));
    }
    final wrong=BuildingFact.fromJson({'value':'1902','confidence':'verified','sources':[{'value':'1910','confidence':'verified','source':{'url':'https://example.org/actual'}}]});
    expect(projectResearchMode(wrong,strict:true).value,'1910');
    final stale=HouseData(name:'Exact',address:'Address',year:'1902',hasCanonicalFacts:true,buildingFacts:{'years':valid});
    expect(applyBuildingResearch(stale,null,const {},strict:true).year,'1902');
    expect(applyBuildingResearch(stale,null,const {'years':BuildingFact()},strict:true,serverFiltered:{'years'}).year,isNull);
    expect(applyBuildingResearch(stale,null,const {},strict:true,serverFiltered:{'years'}).year,isNull);
    final legacy=HouseData(name:'Exact',address:'Address',purpose:const HousePurpose(now:'Wrong',was:''),
      researchFacts:{'purpose':ResearchFact(aiFound:false,verifiedPurpose:true,value:'Different',source:Uri.parse('https://example.org/use'))});
    expect(applyBuildingResearch(legacy,legacy.purpose,const {},strict:true).purpose?.now,isEmpty);
    final exact=HouseData(name:'Exact',address:'Address',purpose:HousePurpose(now:'Museum',was:'',
      sources:[Uri.parse('https://example.org/shared-uncertain')]),
      researchFacts:{'purpose':ResearchFact(aiFound:false,verifiedPurpose:true,value:'Museum',source:Uri.parse('https://example.org/verified'))});
    final precise=applyBuildingResearch(exact,exact.purpose,const {},strict:true);
    expect(precise.purpose?.now,'Museum');
    expect(precise.accuracy('purpose')!.sources.map((source)=>source.url.toString()),['https://example.org/verified']);

  });

  test('strict conflict keys follow exact server controlled vocabulary and verified ties',(){
    BuildingFactSource src(String value, [String url='https://example.org/record']) =>
      BuildingFactSource(value:value,url:Uri.parse(url),confidence:BuildingFactConfidence.verified);
    final groups=[
      ['Museum','музей','พิพิธภัณฑ์'],['hotel','гостиница','отель','โรงแรม'],
      ['post office','почта','почтамт','ที่ทำการไปรษณีย์'],['school','школа','โรงเรียน'],
      ['library','библиотека','ห้องสมุด'],['hospital','больница','โรงพยาบาล'],
      ['office building','office','офис','офисное здание'],['residential building','жилой дом'],
      ['warehouse','склад'],['theatre','theater','театр','โรงละคร'],['church','церковь'],
      ['market','рынок'],['bank','банк'],['palace','дворец'],['unknown use','UNKNOWN   USE'],
    ];
    for(final group in groups){
      final projected=projectResearchMode(BuildingFact(value:group.first,confidence:BuildingFactConfidence.verified,
        sources:group.map((word)=>src(word)).toList()),field:'purpose',strict:true);
      expect(projected.conflict,isFalse,reason:group.toString());
      expect(projected.value,group.first);
    }
    final tie=projectResearchMode(BuildingFact(value:'1902',confidence:BuildingFactConfidence.verified,
      sources:[src('1902'),src('1910')]),field:'years',strict:true);
    expect(tie.value,isNull);expect(tie.conflict,isTrue);
    final unrelated=projectResearchMode(BuildingFact(confidence:BuildingFactConfidence.conflict,
      sources:[src('Museum'),src('Музей')]),field:'style',strict:true);
    expect(unrelated.conflict,isTrue);
    final whitespace=projectResearchMode(BuildingFact(confidence:BuildingFactConfidence.conflict,
      sources:[src(' Art   Deco '),src('art deco')]),field:'style',strict:true);
    expect(whitespace.conflict,isFalse);
    for(final url in ['https://example.local/record','https://example.internal/record','https://source/record',
      'https://source.invalid/record','https://source.example.org:8443/record','https://user@source.example.org/record',
      'https://[::1]/record','https://source.example.org/record?token=secret','https://source.example.org/record#fragment']){
      expect(projectResearchMode(BuildingFact(value:'1902',confidence:BuildingFactConfidence.verified,
        sources:[src('1902',url)]),strict:true).value,isNull,reason:url);
    }
    for(final url in ['https://prawdom.ru/dom.php?hm=1-ya-parkovaya_2','https://www.moscowmap.ru/adress_all.asp?dom=123']){
      expect(projectResearchMode(BuildingFact(value:'1902',confidence:BuildingFactConfidence.verified,
        sources:[src('1902',url)]),strict:true).value,'1902');
    }
  });

  testWidgets('changing accuracy rereads one durable job and never POSTs', (tester) async {
    const city = 'msk';
    final id = fixture.id(city);
    final path = '/v1/building-research/$id';
    SharedPreferences.setMockInitialValues({
      'appearance.design': 'glass',
      'appearance.animations': false,
      'appearance.themeMode': 'dark',
      'location.city': city,
      'location.cities': json.encode(catalog()),
      'location.research_accuracy': 'expanded',
      'account.session': 'owner',
    });
    final calls = <http.Request>[];
    await http.runWithClient(
      () async {
        await launch(tester, width: 390, loadCities: true);
        await _open(tester, city, 'glass');
        final summary = find.byType(BuildingReliabilitySummary);
        final card = find.byType(BuildingCardFacts);
        await tester.ensureVisible(summary);
        final context = tester.element(card);
        final cubit = context.read<CityCubit>();
        expect(tester.widget<BuildingCardFacts>(card).house.purpose?.now, 'Музей');
        await cubit.setResearchAccuracy(ResearchAccuracy.strict);
        await tester.pumpAndSettle();
        final strict = tester.widget<BuildingCardFacts>(card);
        expect(strict.house.purpose?.now, isNot('Музей'));
        expect(strict.filteredFields, contains('purpose'));
        expect(strict.house.year, isNull);
        expect(strict.mode, ResearchAccuracy.strict);
        await cubit.setResearchAccuracy(ResearchAccuracy.expanded);
        await tester.pumpAndSettle();
        expect(tester.widget<BuildingCardFacts>(card).house.purpose?.now, 'Музей');
        expect(calls.where((r) => r.method != 'GET'), isEmpty);
        expect(calls.where((r) => r.url.path == path)
            .map((r) => r.url.queryParameters['accuracy']), containsAll(['expanded', 'strict']));
        await openBuildingSupplement(tester);
        expect(find.byKey(const ValueKey('unified-research-start')), findsNothing);
        expect(tester.takeException(), isNull);
      },
      () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == '/v1/cities') return fixture.jsonResponse(catalog());
        if (r.url.path == '/v1/city/houses') return fixture.jsonResponse({
          'houses': [_missingPurpose(city)], 'total': 1,
        });
        if (r.url.path == '/v1/feature/$id') return fixture.jsonResponse({
          ...fixture.detail(city),
          'info': const <String, dynamic>{},
          'house': _missingPurpose(city),
        });
        if (r.url.path == path) {
          final accuracy = r.url.queryParameters['accuracy'];
          final strict = accuracy == 'strict';
          return fixture.jsonResponse({
            ...answer(city, id, 'partial', job: true, facts: !strict),
            'accuracy': accuracy,
            'filtered_fields': [if (strict) 'purpose'],
          });
        }
        return http.Response('', 404);
      }),
    );
  });

  for (final (city, design, width) in [
    ('spb', 'glass', 390.0),
    ('samui', 'classic', 320.0),
    ('msk', 'glass', 320.0),
    ('bangkok', 'classic', 390.0),
    ('nyc', 'glass', 390.0),
  ]) {
    testWidgets(
      '$city $design has one information action and restores shared facts by GET',
      (tester) async {
        final id = city == 'spb' ? _spbId : city == 'nyc' ? nyc.empire : fixture.id(city);
        final path = '/v1/building-research/$id';
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'appearance.themeMode': design == 'glass' ? 'dark' : 'light',
          'location.city': city,
          'location.cities': json.encode(catalog()),
          'account.session': 'owner',
        });
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        final calls = <http.Request>[];
        var started = false;
        await http.runWithClient(
          () async {
            await launch(tester, width: width, loadCities: true);
            await _open(tester, city, design, supplement: true);
            final action = find.byKey(const ValueKey('unified-research-start'));
            await tester.scrollUntilVisible(
              action,
              140,
              scrollable: buildingDetailScrollable(),
            );
            await tester.ensureVisible(action);
            await tester.pumpAndSettle();
            expect(find.text('Найти сведения'), findsOneWidget);
            expect(find.text('Найти назначение'), findsNothing);
            expect(calls.where((r) => r.method == 'POST'), isEmpty);
            await tester.tap(action);
            await tester.pumpAndSettle();
            expect(find.byType(ResearchDesk), findsOneWidget);
            expect(find.text('Читаю источники'), findsOneWidget);
            expect(action, findsNothing);
            await tester.pump(const Duration(seconds: 3));
            await tester.pumpAndSettle();
            expect(action, findsNothing);
            await closeBuildingSupplement(tester);
            final result = find.text(city == 'nyc' ? 'Офисы' : 'Музей');
            if (result.evaluate().isEmpty)
              await tester.scrollUntilVisible(
                result,
                -120,
                scrollable: buildingDetailScrollable(),
              );
            expect(result, findsOneWidget);
            expect(find.textContaining('Найдено ИИ'), findsWidgets);
            expect(calls.where((r) => r.method == 'POST'), hasLength(1));
            expect(action, findsNothing);
            if (city != 'nyc') {
              await openBuildingSupplement(tester);
              final missing = find.byKey(const ValueKey('building-search-result'));
              if (missing.evaluate().isEmpty)
                await tester.scrollUntilVisible(
                  missing,
                  120,
                  scrollable: buildingDetailScrollable(),
                );
              expect(missing, findsOneWidget);
            }
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            calls.add(r);
            if (r.url.path == '/v1/cities')
              return fixture.jsonResponse(catalog());
            if (r.url.path == '/v1/city/houses')
              return fixture.jsonResponse({
                'houses': [city == 'nyc' ? nyc.house(id) : _missingPurpose(city)],
                'total': 1,
              });
            if (r.url.path == '/v1/feature/$id')
              return fixture.jsonResponse({
                ...(city == 'nyc' ? nyc.detail(id) : fixture.detail(city)),
                if (city != 'nyc') 'info': const <String, dynamic>{},
                'house': city == 'nyc' ? nyc.house(id) : _missingPurpose(city),
                'purpose_search_available': true,
              });
            if (r.url.path == '/v1/purpose/$_spbId')
              return http.Response('', 204);
            if (r.url.path == path) {
              expect(r.url.queryParameters, {'city': city, 'accuracy': 'balanced'});
              if (r.method == 'POST') {
                expect(r.headers['authorization'], 'Bearer owner');
                expect(r.headers['x-steria-intent'], 'explicit-search');
                started = true;
                return fixture.jsonResponse(
                  answer(
                    city,
                    id,
                    'running',
                    job: true,
                    stage: 'reading_sources',
                  ),
                  202,
                );
              }
              expect(r.headers['x-steria-intent'], isNull);
              return fixture.jsonResponse(
                started
                    ? answer(city, id, city == 'nyc' ? 'known' : 'partial', job: true, facts: true)
                    : answer(city, id, 'not_tried', available: true),
              );
            }
            return http.Response('', 404);
          }),
        );
      },
    );
  }

  testWidgets('ambiguous curated SPB media ID never admits unified or legacy text search', (tester) async {
    SharedPreferences.setMockInitialValues({
      'appearance.design': 'glass',
      'appearance.animations': false,
      'location.cities': json.encode(catalog()),
      'account.session': 'owner',
    });
    final calls = <http.Request>[];
    final ambiguous = featuredHouses.singleWhere(
      (house) => house.name == 'Особняк Кшесинской',
    );
    await http.runWithClient(
      () async {
        await launch(tester, loadCities: true);
        GlassHousePage.open(tester.element(find.byType(Scaffold).first), ambiguous);
        await tester.pumpAndSettle();
        await openBuildingSupplement(tester);
        expect(find.text('Не можем точно определить здание'), findsOneWidget);
        expect(find.byKey(const ValueKey('unified-research-start')), findsNothing);
        expect(find.text('Найти назначение'), findsNothing);
        expect(calls.where((r) => r.url.path.startsWith('/v1/building-research/')), isEmpty);
        expect(calls.where((r) => r.method == 'POST'), isEmpty);
        expect(tester.takeException(), isNull);
      },
      () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == '/v1/cities') return fixture.jsonResponse(catalog());
        return http.Response('', 404);
      }),
    );
  });

  testWidgets('close running card, reopen cached result with no duplicate POST', (tester) async {
    SharedPreferences.setMockInitialValues({
      'appearance.design': 'glass',
      'appearance.animations': false,
      'location.cities': json.encode(catalog()),
      'account.session': 'owner',
    });
    final calls = <http.Request>[];
    var started = false;
    await http.runWithClient(
      () async {
        await launch(tester, loadCities: true);
        await _open(tester, 'spb', 'glass', supplement: true);
        final action = find.byKey(const ValueKey('unified-research-start'));
        await tester.scrollUntilVisible(action, 120, scrollable: buildingDetailScrollable());
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(find.byType(ResearchDesk), findsOneWidget);
        expect(action, findsNothing);
        await closeBuildingSupplement(tester);
        Navigator.of(tester.element(find.byType(BuildingCardFacts))).pop();
        await tester.pumpAndSettle();
        await _open(tester, 'spb', 'glass');
        expect(find.text('Музей'), findsOneWidget);
        await openBuildingSupplement(tester);
        expect(action, findsNothing);
        final research = calls.where((r) => r.url.path == '/v1/building-research/$_spbId');
        expect(research.where((r) => r.method == 'POST'), hasLength(1));
        expect(research.where((r) => r.method == 'GET').length, greaterThanOrEqualTo(2));
        expect(tester.takeException(), isNull);
      },
      () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == '/v1/cities') return fixture.jsonResponse(catalog());
        if (r.url.path == '/v1/purpose/$_spbId') return http.Response('', 204);
        if (r.url.path == '/v1/building-research/$_spbId') {
          if (r.method == 'POST') {
            started = true;
            return fixture.jsonResponse(answer('spb', _spbId, 'running', job: true, stage: 'reading_sources'), 202);
          }
          return fixture.jsonResponse(started
              ? answer('spb', _spbId, 'partial', job: true, facts: true)
              : answer('spb', _spbId, 'not_tried', available: true));
        }
        return http.Response('', 404);
      }),
    );
  });

  testWidgets(
    'lost submission allows only GET, even if server still says absent',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'glass',
        'appearance.animations': false,
        'location.cities': json.encode(catalog()),
        'account.session': 'owner',
      });
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await launch(tester, loadCities: true);
          await _open(tester, 'spb', 'glass', supplement: true);
          final action = find.byKey(const ValueKey('unified-research-start'));
          await tester.scrollUntilVisible(
            action,
            120,
            scrollable: buildingDetailScrollable(),
          );
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          expect(action.hitTestable(), findsOneWidget);
          await tester.tap(action);
          await tester.pumpAndSettle();
          expect(action, findsNothing);
          final check = find.byKey(const ValueKey('unified-research-check'));
          await tester.ensureVisible(check);
          await tester.pumpAndSettle();
          await tester.tap(check);
          await tester.pumpAndSettle();
          expect(action, findsNothing);
          final cubit = tester.element(find.byType(BuildingCardFacts)).read<CityCubit>();
          await cubit.setResearchAccuracy(ResearchAccuracy.strict);
          await tester.pumpAndSettle();
          expect(action, findsNothing);
          expect(calls.where((r) => r.url.queryParameters['accuracy'] == 'strict' &&
              r.method == 'GET'), isNotEmpty);
          expect(calls.where((r) => r.method == 'POST'), hasLength(1));
          expect(find.text('Найти назначение'), findsNothing);
          expect(tester.takeException(), isNull);
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == '/v1/cities')
            return fixture.jsonResponse(catalog());
          if (r.url.path == '/v1/purpose/$_spbId')
            return http.Response('', 204);
          if (r.url.path == '/v1/building-research/$_spbId')
            return r.method == 'POST'
                ? http.Response('', 503)
                : fixture.jsonResponse(
                    answer('spb', _spbId, 'not_tried', available: true),
                  );
          return http.Response('', 404);
        }),
      );
    },
  );

  for (final (status, reason, expected) in [
    ('not_found', null, 'Искали, но ничего не нашли'),
    ('failed', 'research_failed', 'Поиск прервался из-за сбоя'),
    ('unknown', 'unknown_outcome', 'Не знаем, чем закончился поиск'),
    ('not_tried', 'quota_exhausted', 'Лимит на сегодня исчерпан'),
  ]) {
    testWidgets('terminal/admission state $status/$reason is read-only', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'classic',
        'appearance.animations': false,
        'location.cities': json.encode(catalog()),
        'account.session': 'owner',
      });
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await launch(tester, loadCities: true);
          await _open(tester, 'spb', 'classic', supplement: true);
          final message = find.text(expected);
          if (message.evaluate().isEmpty)
            await tester.scrollUntilVisible(message, 120, scrollable: buildingDetailScrollable());
          expect(message, findsOneWidget);
          expect(find.byKey(const ValueKey('unified-research-start')), findsNothing);
          if (reason == 'quota_exhausted') {
            expect(find.textContaining('Лимит обновится'), findsOneWidget);
          }
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
          expect(tester.takeException(), isNull);
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == '/v1/cities') return fixture.jsonResponse(catalog());
          if (r.url.path == '/v1/purpose/$_spbId') return http.Response('', 204);
          if (r.url.path == '/v1/building-research/$_spbId') {
            final response = answer('spb', _spbId, status, reason: reason);
            response['quota'] = {'remaining': 0, 'global_remaining': 0, 'reset_at': '2027-01-01T00:00:00Z'};
            return fixture.jsonResponse(response);
          }
          return http.Response('', 404);
        }),
      );
    });
  }

  testWidgets('guest sees cached facts but cannot start; no paid fallback', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'appearance.design': 'glass',
      'appearance.animations': false,
      'location.cities': json.encode(catalog()),
    });
    final calls = <http.Request>[];
    await http.runWithClient(
      () async {
        await launch(tester, loadCities: true);
        await _open(tester, 'spb', 'glass');
        expect(find.text('Музей'), findsOneWidget);
        await openBuildingSupplement(tester);
        expect(find.text('Найти назначение'), findsNothing);
        expect(
          find.byKey(const ValueKey('unified-research-start')),
          findsNothing,
        );
        expect(calls.where((r) => r.method == 'POST'), isEmpty);
      },
      () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == '/v1/cities') return fixture.jsonResponse(catalog());
        if (r.url.path == '/v1/purpose/$_spbId') return http.Response('', 204);
        if (r.url.path == '/v1/building-research/$_spbId')
          return fixture.jsonResponse(
            answer('spb', _spbId, 'partial', facts: true),
          );
        return http.Response('', 404);
      }),
    );
  });
  for (final signedIn in [false, true]) {
    testWidgets('unified auth-required state preserves the existing sign-in action signedIn=$signedIn', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'classic', 'appearance.animations': false,
        'location.cities': json.encode(catalog()),
        if (signedIn) 'account.session': 'owner',
      });
      final calls = <http.Request>[];
      await http.runWithClient(() async {
        await launch(tester, loadCities: true);
        await _open(tester, 'spb', 'classic', supplement: true);
        final result = find.text('Чтобы искать сведения, войдите');
        if (result.evaluate().isEmpty) await tester.scrollUntilVisible(result, 120, scrollable:buildingDetailScrollable());
        expect(result, findsOneWidget);
        if (signedIn) {
          expect(find.text('Войти снова'), findsOneWidget);
        } else {
          expect(find.byKey(const ValueKey('card-sign-in')), findsOneWidget);
          expect(find.text('Войдите, чтобы искать недостающие сведения.'), findsOneWidget);
        }
        expect(find.byKey(const ValueKey('unified-research-start')), findsNothing);
        expect(calls.where((r)=>r.method!='GET'),isEmpty);
      }, () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == '/v1/cities') return fixture.jsonResponse(catalog());
        if (r.url.path == '/v1/auth') return fixture.jsonResponse({'providers':['yandex']});
        if (r.url.path == '/v1/building-research/$_spbId') {
          return fixture.jsonResponse(answer('spb',_spbId,'not_tried',available:true,reason:'auth_required'));
        }
        return http.Response('',404);
      }));
    });
  }
  testWidgets('photo still pending keeps GET-only check without inventing a retry or losing authorized search', (tester) async {
    SharedPreferences.setMockInitialValues({
      'appearance.design':'classic','appearance.animations':false,
      'location.cities':json.encode(catalog()),'account.session':'owner',
    });
    final calls=<http.Request>[];
    final path='/v1/building-research/$_spbId';
    await http.runWithClient(() async {
      await launch(tester,loadCities:true);
      await _open(tester,'spb','classic',supplement:true);
      expect(find.text('Фото ещё проверяется.'),findsOneWidget);
      expect(find.byKey(const ValueKey('unified-research-start')),findsOneWidget);
      final check=find.byKey(const ValueKey('unified-research-check'));
      await tester.ensureVisible(check); await tester.pumpAndSettle();
      final before=calls.where((r)=>r.url.path==path).length;
      await tester.tap(check); await tester.pumpAndSettle();
      expect(calls.where((r)=>r.url.path==path).length,greaterThan(before));
      expect(calls.where((r)=>r.method!='GET'),isEmpty);
      expect(find.byKey(const ValueKey('unified-research-start')),findsOneWidget);
    },()=>MockClient((r) async {
      calls.add(r);
      if(r.url.path=='/v1/cities')return fixture.jsonResponse(catalog());
      if(r.url.path==path)return fixture.jsonResponse({
        ...answer('spb',_spbId,'not_tried',available:true),
        'entry_available':false,'auto_image_status':'photo_lookup_pending',
        'quota':{'owner':true,'remaining':3,'global_remaining':10},
      });
      return http.Response('',404);
    }));
  });

  // The real card route, in both designs and every city; HTTP is intercepted
  // and the only automatically writable path is the server entry contract.
  for (final city in ['spb', 'samui', 'msk', 'bangkok', 'nyc']) {
    for (final design in ['glass', 'classic']) {
      testWidgets('$city $design cache-first card: one free entry, GET-only reopen and accuracy', (tester) async {
        final id = city == 'spb' ? _spbId : city == 'nyc' ? nyc.empire : fixture.id(city);
        final path = '/v1/building-research/$id';
        final seed = HouseData(
          cityId: city, featureId: city == 'spb' ? null : id,
          legacyId: city == 'spb' ? id : null,
          name: 'Точный объект', address: 'Точный адрес, 1',
          year: design == 'glass' ? '1890' : null, style: 'Стиль из базы',
          lat: 59.934087, lon: 30.306124,
        );
        SharedPreferences.setMockInitialValues({
          'appearance.design': design, 'appearance.animations': false,
          'location.city': city, 'location.cities': jsonEncode(catalog()),
          'location.research_accuracy': 'expanded',
        });
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
        final calls = <http.Request>[];
        final admitted = Completer<http.Response>();
        bool started = false, done = false;
        Map<String, dynamic> freeResult(String accuracy) => {
          ...answer(city, id, 'partial'),
          'accuracy': accuracy,
          'entry_available': false,
          'free_status': 'known',
          'auto_status': 'disabled',
          'building_facts': {
            'purpose': {
              'value': 'Музей из открытой базы',
              'confidence': 'ai_found',
              'sources': [{
                'value': 'Музей из открытой базы', 'confidence': 'ai_found',
                'precision': 'free_source_literal',
                'source': {'title': 'Открытый архив', 'url': 'https://example.org/free'},
              }],
            },
            // Lower-confidence conflicting proposal must not replace the
            // already-known database construction year.
            'years': _fact('1901', 'ai_found'),
          },
          'found_fields': ['purpose'],
        };
        await http.runWithClient(() async {
          await launch(tester, width: 390, loadCities: true);
          Future<void> openCard() async {
            final ctx = tester.element(find.byType(Scaffold).first);
            if (design == 'glass') {
              GlassHousePage.open(ctx, seed);
            } else {
              Navigator.of(ctx).push(MaterialPageRoute(
                builder: (_) => HousePage(houseData: seed, allowEntry: true),
              ));
            }
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pump();
          }
          expect(calls.where((r) => r.method != 'GET'), isEmpty);
          await openCard();
          // The cache is visible while the admitted free request is held.
          expect(started, isTrue);
          expect(admitted.isCompleted, isFalse);
          if (design == 'glass') expect(find.textContaining('1890'), findsWidgets);
          else expect(find.textContaining('1890'), findsNothing);
          expect(find.textContaining('Стиль из базы'), findsWidgets);
          expect(calls.where((r) => r.method == 'POST'), hasLength(1));
          admitted.complete(fixture.jsonResponse({
            ...answer(city, id, 'not_tried'),
            'accuracy': 'expanded', 'entry_available': false,
            'free_status': 'running', 'auto_status': 'disabled',
          }, 202));
          await tester.pump();
          await tester.pump();
          done = true;
          await tester.pump(const Duration(seconds: 3));
          await tester.pumpAndSettle();
          expect(find.text('Музей из открытой базы'), findsOneWidget);
          expect(find.text('Открытый источник · не проверено'), findsWidgets);
          expect(find.text('1901'), design == 'glass' ? findsNothing : findsOneWidget);
          expect(find.byKey(const ValueKey('building-reliability-summary')), findsOneWidget);
          final cubit = tester.element(find.byType(BuildingCardFacts)).read<CityCubit>();
          await cubit.setResearchAccuracy(ResearchAccuracy.strict);
          await tester.pumpAndSettle();
          expect(find.text('Музей из открытой базы'), findsNothing);
          expect(find.textContaining('1890'), findsNothing);
          expect(find.text('1901'), findsNothing);
          await cubit.setResearchAccuracy(ResearchAccuracy.expanded);
          await tester.pumpAndSettle();
          expect(find.text('Музей из открытой базы'), findsOneWidget);
          Navigator.of(tester.element(find.byType(BuildingCardFacts))).pop();
          await tester.pumpAndSettle();
          await openCard();
          await tester.pumpAndSettle();
          expect(find.text('Музей из открытой базы'), findsOneWidget);
          expect(calls.where((r) => r.method == 'POST'), hasLength(1));
          expect(tester.takeException(), isNull);
        }, () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == '/v1/cities') return fixture.jsonResponse(catalog());
          if (r.url.path == '/v1/city/houses') return fixture.jsonResponse({'houses': [], 'total': 0});
          if (r.url.path == '$path/entry') {
            expect(r.method, 'POST');
            expect(r.headers['x-steria-intent'], 'card-open');
            expect(r.headers['authorization'], isNull);
            expect(started, isFalse);
            started = true;
            return admitted.future;
          }
          expect(r.method, 'GET', reason: r.url.toString());
          if (r.url.path == path) {
            final accuracy = r.url.queryParameters['accuracy']!;
            return fixture.jsonResponse(done ? freeResult(accuracy) : {
              ...answer(city, id, 'not_tried'),
              'accuracy': accuracy,
              'entry_available': !started,
              'free_status': started ? 'running' : 'not_tried',
              'auto_status': 'disabled',
            });
          }
          return http.Response('', 404);
        }));
      });
    }
  }

  testWidgets('new free-entry contract is not an automatic paid endpoint and complete cache never enters', (tester) async {
    SharedPreferences.setMockInitialValues({
      'appearance.design': 'glass', 'appearance.animations': false,
      'location.cities': jsonEncode(catalog()), 'account.session': 'owner',
    });
    final posts = <http.Request>[];
    await http.runWithClient(() async {
      await launch(tester, loadCities: true);
      await _open(tester, 'spb', 'glass');
      expect(find.textContaining('1890'), findsWidgets);
      await openBuildingSupplement(tester);
      expect(posts, isEmpty);
      expect(find.byKey(const ValueKey('unified-research-start')), findsNothing);
    }, () => MockClient((r) async {
      if (r.method != 'GET') posts.add(r);
      if (r.url.path == '/v1/cities') return fixture.jsonResponse(catalog());
      if (r.url.path == '/v1/building-research/$_spbId') return fixture.jsonResponse({
        ...answer('spb', _spbId, 'known', reason: 'all_known'),
        'entry_available': false, 'free_status': 'known',
        'auto_status': 'ineligible',
        'building_facts': {
          'years': _fact('1890', 'verified'),
          'style': _fact('Классицизм', 'source_reported'),
          'purpose': _fact('Музей', 'verified'),
        },
      });
      return http.Response('', 404);
    }));
  });

  testWidgets('lost automatic entry remains GET-only on check, mode change and reopen', (tester) async {
    SharedPreferences.setMockInitialValues({
      'appearance.design': 'classic', 'appearance.animations': false,
      'location.cities': jsonEncode(catalog()),
    });
    final path = '/v1/building-research/$_spbId';
    final posts = <http.Request>[];
    await http.runWithClient(() async {
      await launch(tester, loadCities: true);
      await _open(tester, 'spb', 'classic');
      expect(posts, hasLength(1));
      await openBuildingSupplement(tester);
      final check = find.byKey(const ValueKey('unified-research-check'));
      await tester.ensureVisible(check);
      await tester.pumpAndSettle();
      await tester.tap(check);
      await tester.pumpAndSettle();
      final city = tester.element(find.byType(BuildingCardFacts)).read<CityCubit>();
      await city.setResearchAccuracy(ResearchAccuracy.expanded);
      await tester.pumpAndSettle();
      await closeBuildingSupplement(tester);
      Navigator.of(tester.element(find.byType(BuildingCardFacts))).pop();
      await tester.pumpAndSettle();
      await _open(tester, 'spb', 'classic', supplement: true);
      expect(posts, hasLength(1));
      expect(find.byKey(const ValueKey('unified-research-start')), findsNothing);
      expect(tester.takeException(), isNull);
    }, () => MockClient((r) async {
      if (r.url.path == '/v1/cities') return fixture.jsonResponse(catalog());
      if (r.method != 'GET') {
        posts.add(r);
        expect(r.url.path, '$path/entry');
        expect(r.headers['x-steria-intent'], 'card-open');
        throw http.ClientException('lost mocked entry acknowledgement');
      }
      if (r.url.path == path) return fixture.jsonResponse({
        ...answer('spb', _spbId, 'not_tried'),
        'accuracy': r.url.queryParameters['accuracy'],
        'entry_available': true, 'free_status': 'not_tried',
        'auto_status': 'disabled',
      });
      return http.Response('', 404);
    }));
  });

  testWidgets('owner automatic continuation uses only unified entry, never independent paid or drawing POST', (tester) async {
    SharedPreferences.setMockInitialValues({
      'appearance.design': 'glass', 'appearance.animations': false,
      'location.cities': jsonEncode(catalog()), 'account.session': 'owner-fixture',
    });
    final path = '/v1/building-research/$_spbId';
    final posts = <http.Request>[];
    var admitted = false;
    await http.runWithClient(() async {
      await launch(tester, loadCities: true);
      await _open(tester, 'spb', 'glass');
      expect(posts, hasLength(1));
      expect(posts.single.url.path, '$path/entry');
      expect(posts.single.headers['authorization'], 'Bearer owner-fixture');
      expect(posts.single.headers['x-steria-intent'], 'card-open');
      await openBuildingSupplement(tester);
      expect(find.byType(ResearchDesk), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      await closeBuildingSupplement(tester);
      expect(find.text('Музей'), findsOneWidget);
      expect(posts, hasLength(1));
      Navigator.of(tester.element(find.byType(BuildingCardFacts))).pop();
      await tester.pumpAndSettle();
      await _open(tester, 'spb', 'glass');
      expect(posts, hasLength(1));
      expect(tester.takeException(), isNull);
    }, () => MockClient((r) async {
      if (r.url.path == '/v1/cities') return fixture.jsonResponse(catalog());
      if (r.method != 'GET') {
        posts.add(r);
        expect(r.url.path, '$path/entry');
        admitted = true;
        return fixture.jsonResponse({
          ...answer('spb', _spbId, 'running', stage: 'reading_sources'),
          'quota': {'owner': true},
          'entry_available': false, 'free_status': 'not_found',
          'auto_status': 'running',
        }, 202);
      }
      if (r.url.path == path) return fixture.jsonResponse({
        ...answer('spb', _spbId, admitted ? 'partial' : 'not_tried', facts: admitted),
        'quota': {'owner': true},
        'entry_available': !admitted, 'free_status': 'not_found',
        'auto_status': admitted ? 'completed' : 'not_tried',
        if (admitted) 'facts_revision': 'revision-1',
      });
      return http.Response('', 404);
    }));
  });

  for (final imageStatus in ['photo_lookup_pending', 'photo_not_found', 'photo_lookup_not_supported']) {
    testWidgets('owner exact card entry recognizes image-only $imageStatus', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'glass', 'appearance.animations': false,
        'location.cities': jsonEncode(catalog()), 'account.session': 'owner-fixture',
      });
      final path = '/v1/building-research/$_spbId';
      final posts = <http.Request>[];
      await http.runWithClient(() async {
        await launch(tester, loadCities: true);
        await _open(tester, 'spb', 'glass');
        expect(posts, hasLength(1));
        expect(posts.single.url.path, '$path/entry');
        expect(posts.single.headers['x-steria-intent'], 'card-open');
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(posts, hasLength(1));
        expect(tester.takeException(), isNull);
      }, () => MockClient((r) async {
        if (r.url.path == '/v1/cities') return fixture.jsonResponse(catalog());
        if (r.method != 'GET') {
          posts.add(r);
          expect(r.url.path, '$path/entry');
          return fixture.jsonResponse({
            ...answer('spb', _spbId, 'not_tried'),
            'quota': {'owner': true}, 'entry_available': false,
            'free_status': 'not_found', 'auto_status': 'completed',
            'auto_image_status': 'running',
          }, 202);
        }
        if (r.url.path == path) return fixture.jsonResponse({
          ...answer('spb', _spbId, 'not_tried'),
          'quota': {'owner': true}, 'entry_available': posts.isEmpty,
          'free_status': 'not_found', 'auto_status': 'completed',
          'auto_image_status': posts.isEmpty ? imageStatus : 'cached',
        });
        return http.Response('', 404);
      }));
    });
  }

  testWidgets('published photo without a new fact refreshes the city feed once, not on return', (tester) async {
    SharedPreferences.setMockInitialValues({
      'appearance.design': 'glass', 'appearance.animations': false,
      'location.city': 'msk', 'location.cities': jsonEncode(catalog()),
      'account.session': 'owner-fixture',
    });
    final id = fixture.id('msk');
    final path = '/v1/building-research/$id';
    final requests = <http.Request>[];
    var admitted = false;
    var published = false;
    int feeds() => requests.where((r) => r.url.path == '/v1/city/houses').length;
    await http.runWithClient(() async {
      await launch(tester, loadCities: true);
      final city = tester.element(find.text('Parity msk').first).read<CityCubit>();
      final initial = feeds();
      expect(city.feedCache('msk')!.first.photo, isNull);
      await tester.tap(find.text('Parity msk').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(admitted, isTrue);
      expect(feeds(), initial);
      published = true;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(feeds(), initial + 1);
      expect(city.feedCache('msk')!.first.photo, isNotNull);
      Navigator.of(tester.element(find.byType(BuildingCardFacts))).pop();
      await tester.pumpAndSettle();
      expect(feeds(), initial + 1);
      expect(requests.where((r) => r.method == 'POST').map((r) => r.url.path),
          ['$path/entry']);
      expect(tester.takeException(), isNull);
    }, () => MockClient((r) async {
      requests.add(r);
      if (r.url.path == '/v1/cities') return fixture.jsonResponse(catalog());
      if (r.url.path == '/v1/city/houses') return fixture.jsonResponse({
        'houses': [photo.house('msk', photo: published)], 'total': 1,
      });
      if (r.url.path == '$path/entry') {
        expect(r.method, 'POST');
        admitted = true;
        return fixture.jsonResponse({
          ...answer('msk', id, 'not_tried'),
          'quota': {'owner': true}, 'entry_available': false,
          'free_status': 'not_found', 'auto_status': 'completed',
          'auto_image_status': 'photo_searching',
        }, 202);
      }
      if (r.url.path == path) return fixture.jsonResponse({
        ...answer('msk', id, 'not_tried'),
        'quota': {'owner': true}, 'entry_available': !admitted,
        'free_status': 'not_found', 'auto_status': 'completed',
        'auto_image_status': published ? 'ready_photo' :
            admitted ? 'photo_searching' : 'photo_lookup_pending',
      });
      if (r.url.path == '/v1/feature/$id') return fixture.jsonResponse({
        'id': id, 'city': 'msk', 'status': 'partial',
        'house': photo.house('msk', photo: published),
        'photo_status': published ? 'ready' : 'not_tried',
      });
      return http.Response('', 404);
    }));
  });

  test('auto evidence cannot replace established year and preserves a declared conflict', () {
    const known = HouseData(name:'Точный дом',address:'Адрес',year:'1890');
    final conflict = BuildingFact.parseMap({
      'years':{'confidence':'conflict','conflict':true,'sources':[
        {'value':'1901','confidence':'ai_found','source':{'title':'Архив','url':'https://example.org/year'}},
      ]},
    });
    final projected = applyBuildingResearch(known,null,conflict);
    expect(projected.year,'1890');
    expect(projected.accuracy('years')?.conflict,isTrue);
    expect(projected.accuracy('years')?.sources.single.value,'1901');
    final strict = applyBuildingResearch(known,null,conflict,strict:true);
    expect(strict.year,isNull);
    expect(strict.accuracy('years')?.sources.where((s)=>s.value=='1901'),isEmpty);
  });

  testWidgets('restored/shared card is only a read even if owner auto entry is advertised', (tester) async {
    SharedPreferences.setMockInitialValues({
      'appearance.design':'glass','appearance.animations':false,
      'location.cities':jsonEncode(catalog()),'account.session':'owner-fixture',
    });
    final posts = <http.Request>[];
    await http.runWithClient(() async {
      await launch(tester,loadCities:true);
      final ctx = tester.element(find.byType(Scaffold).first);
      GlassHousePage.open(ctx,_spb,allowEntry:false);
      await tester.pumpAndSettle();
      expect(posts,isEmpty);
      Navigator.of(tester.element(find.byType(BuildingCardFacts))).pop();
      await tester.pumpAndSettle();
      // A direct/shared initial card constructor defaults to read-only.
      Navigator.of(ctx).push(MaterialPageRoute(builder:(_)=>const GlassHousePage(house:_spb)));
      await tester.pumpAndSettle();
      expect(posts,isEmpty);
    },()=>MockClient((r)async{
      if(r.method!='GET')posts.add(r);
      if(r.url.path=='/v1/cities')return fixture.jsonResponse(catalog());
      if(r.url.path=='/v1/building-research/$_spbId')return fixture.jsonResponse({
        ...answer('spb',_spbId,'not_tried'),
        'quota':{'owner':true},'entry_available':true,
        'free_status':'not_found','auto_status':'not_tried',
      });
      return http.Response('',404);
    }));
  });


  for (final collapseBeforeReply in [false,true]) {
    testWidgets('map admission only at settled full, collapse before reply=$collapseBeforeReply', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design':'classic','appearance.animations':false,
        'location.cities':jsonEncode(catalog()),'location.city':'spb',
        'account.session':'owner-fixture',
      });
      final gate=ValueNotifier<bool>(collapseBeforeReply);
      final replacement=ValueNotifier<bool>(false);
      final gates=ValueNotifier<ValueNotifier<bool>>(gate);
      addTearDown(gates.dispose);
      addTearDown(replacement.dispose);
      addTearDown(gate.dispose);
      final read=Completer<http.Response>();
      final calls=<http.Request>[];
      final path='/v1/building-research/$_spbId';
      final eligible={
        ...answer('spb',_spbId,'not_tried'),
        'entry_available':true, 'free_status':'not_tried','auto_status':'disabled',
      };
      await http.runWithClient(()async{
        await launch(tester,loadCities:true);
        final ctx=tester.element(find.byType(Scaffold).first);
        Navigator.of(ctx).push(MaterialPageRoute(builder:(_)=>Scaffold(
          body:ValueListenableBuilder<ValueNotifier<bool>>(valueListenable:gates,
            builder:(_,active,child)=>UnifiedBuildingResearch(house:_spb,
              identity:const BuildingResearchIdentity('spb',_spbId),
              settledEntry:active,
              builder:(_,answer,controls)=>Text(answer==null?'Жду':'Прочитано'))),
        )));
        await tester.pump(); await tester.pump(const Duration(milliseconds:350));
        if(collapseBeforeReply) {
          gate.value=false;
          gates.value=replacement; await tester.pump();
          gate.value=true; // detached previous signal must not authorize entry
        }
        expect(calls.where((r)=>r.method!='GET'),isEmpty);
        read.complete(fixture.jsonResponse(eligible)); await tester.pump();
        expect(find.text('Прочитано'),findsOneWidget);
        expect(calls.where((r)=>r.method!='GET'),isEmpty);
        gates.value.value=true; await tester.pumpAndSettle();
        expect(calls.where((r)=>r.method=='POST').map((r)=>r.url.path),['$path/entry']);
        gates.value.value=false; await tester.pump();
        gates.value.value=true; await tester.pumpAndSettle();
        expect(calls.where((r)=>r.method=='POST'),hasLength(1));
        Navigator.of(tester.element(find.byType(UnifiedBuildingResearch))).pop();
        await tester.pumpAndSettle();
        expect(tester.takeException(),isNull);
      },()=>MockClient((r)async{
        calls.add(r);
        if(r.url.path=='/v1/cities')return fixture.jsonResponse(catalog());
        if(r.url.path=='/v1/city/houses')return fixture.jsonResponse({'houses':[],'total':0});
        if(r.url.path=='$path/entry'){
          expect(r.method,'POST');
          return fixture.jsonResponse({...answer('spb',_spbId,'partial'),
            'entry_available':false,'free_status':'known','auto_status':'disabled'});
        }
        expect(r.method,'GET');
        if(r.url.path==path)return read.future;
        return http.Response('',404);
      }));
    });
  }
  testWidgets('retained active research status and deferred legacy media read pause while collapsed', (tester) async {
    SharedPreferences.setMockInitialValues({'appearance.design':'classic','appearance.animations':false,
      'location.cities':jsonEncode(catalog()),'location.city':'spb','account.session':'owner-fixture'});
    final full=ValueNotifier<bool>(true),first=Completer<http.Response>();
    addTearDown(full.dispose);
    final path='/v1/building-research/$_spbId';
    final requests=<http.Request>[];
    int statusReads()=>requests.where((r)=>r.url.path==path).length;
    int mediaReads()=>requests.where((r)=>r.url.path=='/v1/house/id/$_spbId').length;
    final active={...answer('spb',_spbId,'running',stage:'reading_sources'),
      'entry_available':false,'free_status':'not_found','auto_status':'running','auto_image_status':'reserved'};
    await http.runWithClient(()async{
      await launch(tester,loadCities:true);
      final ctx=tester.element(find.byType(Scaffold).first);
      Navigator.of(ctx).push(MaterialPageRoute(builder:(_)=>Scaffold(
        body:UnifiedBuildingResearch(house:_spb,identity:const BuildingResearchIdentity('spb',_spbId),
          settledEntry:full,builder:(_,answer,controls)=>Text(answer==null?'Жду':'Прочитано')))));
      await tester.pump();await tester.pump(const Duration(milliseconds:350));
      expect(statusReads(),1);expect(mediaReads(),0);
      full.value=false;first.complete(fixture.jsonResponse(active,202));await tester.pump();
      expect(find.text('Прочитано'),findsOneWidget);
      await tester.pump(const Duration(seconds:12));
      expect(statusReads(),1);expect(mediaReads(),0);
      full.value=true;await tester.pump();
      expect(statusReads(),2);expect(mediaReads(),1);
      full.value=false;await tester.pump(const Duration(seconds:12));
      expect(statusReads(),2);expect(requests.every((r)=>r.method=='GET'),isTrue);
      Navigator.of(tester.element(find.byType(UnifiedBuildingResearch))).pop();
      await tester.pumpAndSettle();expect(tester.takeException(),isNull);
    },()=>MockClient((r)async{
      requests.add(r);
      if(r.url.path=='/v1/cities')return fixture.jsonResponse(catalog());
      if(r.url.path=='/v1/city/houses')return fixture.jsonResponse({'houses':[],'total':0});
      if(r.url.path==path)return statusReads()==1?first.future:fixture.jsonResponse(active,202);
      return http.Response('',404);
    }));
  });

}
