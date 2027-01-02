import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/api/owner_http.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/widgets/building_reliability.dart';
import 'owner_access_gate_test.dart' as gate;
import 'metropolises_test.dart' as catalog;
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
  const cases = [
    ('bangkok-osm-way-1196018775', 'heritage_status',
      'Возможная связь — Мечеть Сайфи (Белый дом): в реестре, публикация 21.12.2018',
      'thai_register_probable_point', 'heritage_register_notice', 'Реестр памятников',
      'https://data.go.th/en/dataset/gis-finearts', 'Fine Arts Department / BKKx', true),
    ('bangkok-osm-way-79627137', 'condominium_registered',
      'Ivy Sathorn: 25.12.2009, № 13/2552',
      'thai_register_condo_name', 'condominium_registration_notice', 'Регистрация кондоминиума',
      'https://www.dol.go.th/building/824545894354522112/', 'Department of Lands', false),
  ];
  for (final design in ['glass', 'classic']) {
    for (final owner in [true, false]) {
      for (final (id, key, value, match, precision, label, url, title, probable) in cases) {
        testWidgets('actual $design ${owner ? 'owner' : 'guest'} Bangkok $key remains separate through all modes', (tester) async {
          SharedPreferences.setMockInitialValues({
            'appearance.design': design, 'appearance.animations': false,
            'location.city': 'bangkok', 'location.research_accuracy': 'expanded',
            'account.session': owner ? 'fixture-owner' : 'fixture-guest',
          });
          final raw = notice(value, match, precision);
          (raw['sources'][0] as Map)['source'] = {'title': title, 'url': url, 'match': match};
          final facts = <String,dynamic>{key: raw, 'years': {'confidence': 'unknown'}};
          final house = <String,dynamic>{
            'city_id': 'bangkok', 'feature_id': id, 'r_adress': '',
            'building_facts': facts,
          };
          final requests = <http.Request>[];
          final address = gate.publicSite.replace(queryParameters: {'city': 'bangkok', 'building': id});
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
              find.byType(BuildingReliabilitySummary)).fields.singleWhere((f) => f.field == key);
            void visible() {
              expect(card().facts.singleWhere((f) => f.field == key).value, value);
              expect(primaryYearText(card().facts.singleWhere((f) => f.field == 'years')), isEmpty);
              expect(field().fact.sources.single.url.toString(), url);
              expect(field().fact.sources.single.match, match);
              expect(find.byType(EvidenceCat), findsOneWidget);
              expect(find.textContaining(label), findsWidgets);
              expect(find.text(value), findsWidgets);
            }
            void hidden() {
              expect(card().facts.any((f) => f.field == key), isFalse);
              expect(field().filtered, isTrue);
              expect(field().fact.value, isNull);
              expect(field().fact.sources, isEmpty);
              expect(find.text(value), findsNothing);
              expect(primaryYearText(card().facts.singleWhere((f) => f.field == 'years')), isEmpty);
            }
            visible();
            await cubit.setResearchAccuracy(ResearchAccuracy.balanced);
            await tester.pumpAndSettle();
            if (probable) { hidden(); } else { visible(); }
            await cubit.setResearchAccuracy(ResearchAccuracy.strict);
            await tester.pumpAndSettle();
            hidden();
            await cubit.setResearchAccuracy(ResearchAccuracy.expanded);
            await tester.pumpAndSettle();
            visible();
            expect(requests.every((r) => r.method == 'GET'), isTrue);
            expect(requests.where((r) => r.url.path == '/v1/feature/$id'), isNotEmpty);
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
            if (r.url.path == '/v1/feature/$id') return catalog.jsonResponse({
              ...catalog.detail('bangkok'), 'id': id, 'name': '', 'address': '',
              'house': house, 'info': {}, 'site_info': {},
              'building_facts': facts, 'status': 'metadata_only',
            });
            if (r.url.path == '/v1/building-research/$id') {
              final mode = r.url.queryParameters['accuracy'];
              final hide = mode == 'strict' || mode == 'balanced' && probable;
              return catalog.jsonResponse({
                'city': 'bangkok', 'id': id, 'requested_id': id, 'status': 'partial',
                'accuracy': mode, 'reason': 'public_read_only',
                'building_facts': hide ? {key: {'confidence': 'unknown'}, 'years': {'confidence': 'unknown'}} : facts,
                'filtered_fields': hide ? [key] : [], 'missing_fields': [],
              });
            }
            return http.Response('', 404);
          }));
        });
      }
    }
  }

}
