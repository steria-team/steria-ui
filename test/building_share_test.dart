import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/building_share_target.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/house/shared_house_repository.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/building_card_header.dart';
import 'package:steriaf/ui/widgets/shared_building_page.dart';

import 'launch.dart';
import 'metropolises_test.dart' as fixture;

final base = Uri.parse('https://steria-team.github.io/steria-ui/');
final legacyRaw = <String, dynamic>{
  'r_name': 'Точный дом',
  'r_adress': '1-я Конная Лахта22',
  'r_years_string': '1900–1910',
  'r_style': 'Модерн',
  'r_architect': 'А. Архитектор',
  'lat': 60.008407,
  'lon': 30.119141,
};
final exactLegacy = legacyBuildingId(
  legacyRaw['r_adress'],
  legacyRaw['lat'],
  legacyRaw['lon'],
)!;
http.Response jsonResult(Object body, [int status = 200]) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  test(
    'exact links do not retain private query, fragment or stale address',
    () {
      final source = Uri.parse(
        'https://steria-team.github.io/steria-ui/?signin=secret#/settings',
      );
      for (final (city, id) in [
        ('spb', exactLegacy),
        ('samui', 'samui-osm-way-3'),
        ('msk', 'msk-osm-relation-4'),
        ('bangkok', 'bangkok-osm-way-5'),
        ('nyc', 'nyc-oti-6'),
      ]) {
        final target = BuildingShareTarget.exact(city, id)!;
        final uri = target.link(source);
        expect(uri.path, '/steria-ui/');
        expect(uri.queryParameters, {'city': city, 'building': id});
        expect(uri.fragment, isEmpty);
        expect(BuildingShareTarget.parse(uri)?.id, id);
        expect(
          BuildingShareTarget.parse(uri.replace(fragment: '/house'))?.city,
          city,
        );
      }
      for (final query in [
        'city=spb&building=msk-osm-way-4',
        'city=msk&building=samui-osm-way-4',
        'city=nyc&building=nyc-osm-way-2',
        'city=invalid&building=x',
        'city=spb&building=$exactLegacy&city=msk',
        'city=spb&building=$exactLegacy&token=secret',
        'city=spb&building=a/b',
        'city=msk&building=msk-osm-way-0',
      ]) {
        expect(
          BuildingShareTarget.parse(base.replace(query: query)),
          isNull,
          reason: query,
        );
      }
      final oauth = base.replace(
        query: 'city=spb&building=$exactLegacy&signin=ticket',
      );
      expect(BuildingShareTarget.isIncoming(oauth), isFalse);
      expect(SharedBuildingLaunch.fromUri(oauth), isNull);
      final startup = SharedBuildingLaunch.fromUri(
        BuildingShareTarget.exact('spb', exactLegacy)!.link(base),
      )!;
      expect(startup.claim(), isTrue);
      expect(startup.claim(), isFalse);
    },
  );

  test('legacy ID is raw address plus coordinate and never guesses a neighboring curated house', () {
    final a = HouseData.fromJson(legacyRaw),
        b = HouseData.fromJson({
          ...legacyRaw,
          'lat': 60.0088,
          'lon': 30.118017,
        });
    expect(a.legacyId, isNot(b.legacyId));
    final canonical = HouseData.fromJson({
      ...legacyRaw,
      'building_facts': {
        'address': {'value': 'Короткий адрес', 'confidence': 'source_reported'},
      },
    });
    expect(canonical.address, 'Короткий адрес');
    expect(canonical.legacyId, a.legacyId);
    expect(
      BuildingShareTarget.forHouse(featuredHouses.first)?.id,
      '46c21a0ced64be76',
    );
    final ks = featuredHouses.singleWhere(
      (h) => h.name == 'Особняк Кшесинской',
    );
    expect(ks.legacyIdentityAmbiguous, isTrue);
    expect(BuildingShareTarget.forHouse(ks), isNull);
    expect(buildingDirections(ks), isNull);
    expect(ks.lat, 59.95455); // General map point remains intact.
    expect(ks.lon, 30.32523);
  });

  test('public exact reads contain no auth or auto-photo and mismatches fail closed', () async {
    final spb = BuildingShareTarget.exact('spb', exactLegacy)!;
    final msk = BuildingShareTarget.exact('msk', 'msk-osm-way-42')!;
    final calls = <Uri>[];
    final repository = SharedHouseRepository(
      get: (uri, {headers}) async {
        calls.add(uri);
        expect(headers, isNull);
        if (uri.path.contains('/house/id/'))
          return jsonResult({...legacyRaw, 'legacy_id': exactLegacy});
        return jsonResult({
          'city': 'msk',
          'id': msk.id,
          'lat': 55.75,
          'lon': 37.62,
          'house': fixture.house('msk'),
        });
      },
    );
    final first = await repository.load(spb);
    expect(first.openedFromShare, isTrue);
    expect(first.legacyId, exactLegacy);
    expect(first.signInTarget, 'steria-shared://spb/$exactLegacy');
    final projected = applyBuildingResearch(first, null, {
      'purpose': const BuildingFact(
        value: 'Музей',
        confidence: BuildingFactConfidence.sourceReported,
      ),
    });
    expect(projected.openedFromShare, isTrue);
    expect(projected.legacyId, exactLegacy);
    expect(projected.signInTarget, first.signInTarget);
    expect(BuildingResearchIdentity.of(projected)?.id, exactLegacy);
    final second = await repository.load(msk);
    expect(second.openedFromShare, isTrue);
    expect(second.featureId, msk.id);
    expect(second.signInTarget, 'steria-shared://msk/${msk.id}');
    expect(calls.first.path, '/v1/house/id/$exactLegacy');
    expect(calls.last.queryParameters, {'city': 'msk'});
    final wrong = SharedHouseRepository(
      get: (_, {headers}) async =>
          jsonResult({...legacyRaw, 'lat': 60.0088, 'legacy_id': exactLegacy}),
    );
    await expectLater(wrong.load(spb), throwsA(isA<SharedHouseNotFound>()));
    final cross = SharedHouseRepository(
      get: (_, {headers}) async => jsonResult({
        'city': 'msk',
        'id': msk.id,
        'house': fixture.house('bangkok'),
      }),
    );
    await expectLater(cross.load(msk), throwsA(isA<SharedHouseNotFound>()));
    final absent = SharedHouseRepository(
      get: (_, {headers}) async => http.Response('', 404),
    );
    await expectLater(absent.load(msk), throwsA(isA<SharedHouseNotFound>()));
    final bare = SharedHouseRepository(
      get: (_, {headers}) async =>
          jsonResult({'city': 'msk', 'id': msk.id, 'lat': 55.75, 'lon': 37.62}),
    );
    expect((await bare.load(msk)).featureId, msk.id);
  });

  test('primary year preserves dates and uncertainty; route uses only stored coordinate', () {
    final legacy = HouseData.fromJson(legacyRaw);
    final legacyFacts = buildingCardFacts(legacy, null);
    expect(primaryYearText(legacyFacts.first), '1900–1910');
    expect(legacyFacts.where((f) => f.field == 'style').single.value, 'Модерн');
    expect(legacyFacts.where((f) => f.field == 'architect').single.value, 'А. Архитектор');
    expect(primaryYearText(const CardFact(field:'years',title:'Год',value:'неизвестно')), '');
    final house = HouseData.fromJson({
      ...legacyRaw,
      'building_facts': {
        'years': {'confidence': 'unknown', 'value': '1900'},
        'style': {
          'confidence': 'conflict',
          'conflict': true,
          'value': 'Модерн',
        },
        'architect': {'confidence': 'ai_found', 'value': 'А. Архитектор'},
      },
    });
    final facts = buildingCardFacts(house, null);
    expect(primaryYearText(facts.first), isEmpty);
    expect(facts.where((f) => f.field == 'style').single.accuracy?.displayConfidence,
        BuildingFactConfidence.conflict);
    expect(facts.where((f) => f.field == 'architect').single.accuracy?.displayConfidence,
        BuildingFactConfidence.aiFound);
    final directions = buildingDirections(legacy)!;
    expect(directions.host, 'www.google.com');
    expect(directions.queryParameters, {
      'api': '1',
      'destination': '60.008407,30.119141',
    });
    expect(
      buildingDirections(const HouseData(name: 'Дом', address: 'Address')),
      isNull,
    );
    expect(
      buildingDirections(
        const HouseData(name: 'Дом', address: 'Address', lat: 999, lon: 0),
      ),
      isNull,
    );
  });

  for (final glass in [false, true]) {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      for(final sheetMode in [false,true]){
      testWidgets(
        'common actions and primary year fit 320px with large text $glass $brightness sheet=$sheetMode',
        (tester) async {
          tester.view.physicalSize = const Size(320, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final house = HouseData.fromJson(legacyRaw);
          final shared = <Uri>[], routed = <Uri>[];var draw=0;
          await tester.pumpWidget(
            MaterialApp(
              theme: glass
                  ? glassThemeData(brightness)
                  : ThemeData(brightness: brightness),
              home: Scaffold(
                body: MediaQuery(
                  data: const MediaQueryData(
                    size: Size(320, 844),
                    textScaler: TextScaler.linear(1.65),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Text(primaryYearText(buildingCardFacts(house, null).first)),
                        BuildingCardActions(
                          house: house,sheetMode:sheetMode,sheetDraw:sheetMode?()=>draw++:null,
                          appBase: base,
                          share: (_, uri) async {
                            shared.add(uri);
                          },
                          directions: (_, uri) async {
                            routed.add(uri);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          expect(shared, isEmpty);
          expect(routed, isEmpty);
          if(sheetMode){
            final target=find.byKey(const ValueKey('map-building-draw'));
            expect(tester.getSize(target).height,greaterThanOrEqualTo(44));
            await tester.tap(target);expect(draw,1);
          }
          await tester.tap(find.byKey(const ValueKey('building-share')));
          await tester.tap(find.byKey(const ValueKey('building-route')));
          expect(shared.single.queryParameters, {
            'city': 'spb',
            'building': exactLegacy,
          });
          expect(
            routed.single.queryParameters['destination'],
            '60.008407,30.119141',
          );
          expect(tester.takeException(), isNull);
        },
      );
      }
    }
  }

  testWidgets(
    'clipboard fallback remains selectable when browser denies copying',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData')
          throw PlatformException(code: 'denied');
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final house = HouseData.fromJson(legacyRaw);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BuildingCardActions(house: house, appBase: base),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('building-share')));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsOneWidget);
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        BuildingShareTarget.forHouse(house)!.link(base).toString(),
      );
      await tester.tap(find.text('Закрыть'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsNothing);
    },
  );

  for (final design in ['glass', 'classic']) {
    testWidgets('$design opens a guest deep link to the exact legacy card', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design,
        'appearance.animations': false,
      });
      final requests = <http.Request>[];
      await http.runWithClient(
        () async {
          await launch(
            tester,
            width: 320,
            address: BuildingShareTarget.exact('spb', exactLegacy)!.link(base),
          );
          expect(find.byKey(const ValueKey('building-primary-year')), findsOneWidget);
          expect(find.text('1900–1910'), findsOneWidget);
          expect(find.text('Модерн'), findsOneWidget);
          expect(find.text('А. Архитектор'), findsOneWidget);
          expect(find.textContaining('1900–1910 ·'), findsNothing);
          expect(find.byKey(const ValueKey('building-share')), findsOneWidget);
          expect(find.byKey(const ValueKey('building-route')), findsOneWidget);
          expect(
            requests.where((r) => r.url.path == '/v1/house/id/$exactLegacy'),
            hasLength(1),
          );
          expect(requests.where((r) => r.method != 'GET'), isEmpty);
          expect(tester.takeException(), isNull);
        },
        () => MockClient((r) async {
          requests.add(r);
          if (r.url.path == '/v1/house/id/$exactLegacy')
            return jsonResult({...legacyRaw, 'legacy_id': exactLegacy});
          return http.Response('', 404);
        }),
      );
    });
    testWidgets('$design invalid public link never opens another building', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design,
        'appearance.animations': false,
      });
      final requests = <http.Request>[];
      await http.runWithClient(
        () async {
          await launch(
            tester,
            width: 320,
            address: base.replace(query: 'city=spb&building=msk-osm-way-42'),
          );
          expect(find.text('Некорректная ссылка на здание'), findsOneWidget);
          expect(find.byKey(const ValueKey('building-share')), findsNothing);
          expect(
            requests.where(
              (r) =>
                  r.url.path.startsWith('/v1/house/id/') ||
                  r.url.path.startsWith('/v1/feature/'),
            ),
            isEmpty,
          );
          expect(requests.where((r) => r.method != 'GET'), isEmpty);
        },
        () => MockClient((r) async {
          requests.add(r);
          return http.Response('', 404);
        }),
      );
    });
    testWidgets(
      '$design exact mapped link switches city without automatic photo or paid start',
      (tester) async {
        final autoCatalog = {
          'cities': [
            for (final city in fixture.catalog()['cities'] as List)
              {
                ...city as Map,
                if (city['id'] == 'msk') 'auto_photo_enabled': true,
              },
          ],
        };
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'account.session': 'fixture',
          'location.cities': jsonEncode(autoCatalog),
          'location.city': 'spb',
        });
        final requests = <http.Request>[];
        final target = BuildingShareTarget.exact('msk', 'msk-osm-way-42')!;
        await http.runWithClient(
          () async {
            await launch(
              tester,
              width: 390,
              address: target.link(base),
              loadCities: true,
            );
            final pageContext = tester.element(
              find.byKey(const ValueKey('building-share')),
            );
            expect(pageContext.read<CityCubit>().state.id, 'msk');
            expect(
              requests.where(
                (r) =>
                    r.method != 'GET' ||
                    r.url.queryParameters.containsKey('auto_photo'),
              ),
              isEmpty,
            );
            expect(
              requests.where((r) => r.url.path == '/v1/feature/${target.id}'),
              isNotEmpty,
            );
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            requests.add(r);
            if (r.url.path == '/v1/cities') return jsonResult(autoCatalog);
            if (r.url.path == '/v1/feature/${target.id}')
              return jsonResult({
                ...fixture.detail('msk'),
                'house': fixture.house('msk'),
              });
            if (r.url.path == '/v1/city/houses')
              return jsonResult({'houses': [], 'total': 0});
            return http.Response('', 404);
          }),
        );
      },
    );
  }
  testWidgets('normal 320-point map action labels fit three equal accessible tiles in one row', (tester) async{
    tester.view.physicalSize=const Size(320,852);tester.view.devicePixelRatio=1;addTearDown(tester.view.reset);
    final house=HouseData.fromJson(legacyRaw);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Padding(padding:const EdgeInsets.symmetric(horizontal:24),
      child:BuildingCardActions(house:house,sheetMode:true,sheetDraw:(){},share:(_,__)async{},directions:(_,__)async{})))));
    final keys=['map-building-draw','building-share','building-route'];
    final rects=[for(final key in keys)tester.getRect(find.byKey(ValueKey(key)))];
    for(final rect in rects){expect(rect.height,greaterThanOrEqualTo(44));expect(rect.width,greaterThanOrEqualTo(44));expect(rect.center.dy,closeTo(rects.first.center.dy,1));}
    expect(tester.takeException(),isNull);
  });

}
