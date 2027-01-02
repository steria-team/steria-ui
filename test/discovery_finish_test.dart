import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/discovery_metadata.dart';
import 'package:steriaf/ui/widgets/house_card.dart';
import 'package:steriaf/ui/widgets/house_image.dart';
import 'package:steriaf/ui/widgets/house_map.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';

import 'launch.dart';
import 'building_detail_navigation.dart';
import 'map_tab_test.dart' as fixture;

const longName =
    'Очень длинное историческое название административного здания на улице';
const longAddress =
    'Улица с очень длинным названием, исторический квартал, дом 125, корпус 7';

HouseData cardHouse({
  String city = 'samui',
  HousePhoto? photo,
  Map<String, BuildingFact> facts = const {},
  String? year,
}) => HouseData(
  name: longName,
  address: longAddress,
  cityId: city,
  featureId: '$city-osm-way-123',
  photo: photo,
  year: year,
  hasCanonicalFacts: true,
  buildingFacts: facts,
);

Map<String, dynamic> mapPoint(
  String id,
  String name,
  double lon,
  double lat,
) => {
  'id': id,
  'type': 'Feature',
  'geometry': {
    'type': 'Point',
    'coordinates': [lon, lat],
  },
  'properties': {'name': name, 'source': 'OpenStreetMap', 'has_info': false},
};

Map<String, dynamic> mapPage(Map<String, dynamic> item) => {
  'type': 'FeatureCollection',
  'features': [item],
  'truncated': false,
};

Future<void> showCard(
  WidgetTester tester,
  HouseData house, {
  required double width,
  required bool dark,
  required double textScale,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? ThemeData.dark() : ThemeData.light(),
      home: Scaffold(
        body: ListView(
          children: [HouseCard(houseData: house, photo: house.photo)],
        ),
      ),
    ),
  );
  if (house.photo != null) {
    await tester.runAsync(() async {
      await precacheImage(
        houseImage(house.photo!),
        tester.element(find.byType(HouseCard)),
      );
    });
  }
  await tester.pumpAndSettle();
}

void main() {
  test('discovery year uses shared verified-only strict precision without changing raw card identity',(){
    const reported=HouseData(name:'Дом',address:'Улица',year:'1900',hasCanonicalFacts:true,
      buildingFacts:{'years':BuildingFact(value:'1900',confidence:BuildingFactConfidence.sourceReported)});
    final verified=HouseData(name:'Дом',address:'Улица',year:'1902',hasCanonicalFacts:true,
      buildingFacts:{'years':BuildingFact(value:'1902',confidence:BuildingFactConfidence.verified,sources:[BuildingFactSource(value:'1902',confidence:BuildingFactConfidence.verified,url:Uri.parse('https://example.org/year'))])});
    expect(discoveryYear(reported,accuracy:ResearchAccuracy.expanded),'1900');
    expect(discoveryYear(reported,accuracy:ResearchAccuracy.strict),isEmpty);
    expect(discoveryYear(verified,accuracy:ResearchAccuracy.strict),'1902');
    expect(discoveryYear(const HouseData(name:'Legacy',address:'Exact',year:'1877'),accuracy:ResearchAccuracy.strict),isEmpty);
    // The old catalogue of Petersburg counts as verified (the owner, 2027).
    const petersburg=HouseData(name:'Legacy',address:'Exact',year:'1877',style:'модерн',cityId:'spb',
      legacyId:'46c21a0ced64be76',
      purpose:HousePurpose(now:'Музей',was:''));
    expect(discoveryYear(petersburg,accuracy:ResearchAccuracy.strict),'1877');
    final strict=applyBuildingResearch(petersburg,petersburg.purpose,const {},strict:true);
    expect(strict.year,'1877');expect(strict.style,'модерн');
    expect(strict.accuracy('years')?.confidence,BuildingFactConfidence.verified);
    expect(strict.purpose?.now,isEmpty);
    expect(filteredResearchFields(petersburg,const {},strict:true),{'purpose'});
    expect(reported.year,'1900');expect(reported.name,'Дом');
  });

  for (final (width, dark, scale) in [
    (320.0, true, 2.0),
    (390.0, false, 1.0),
    (1000.0, true, 2.0),
  ]) {
    testWidgets('Classic real photo card $width / dark $dark / text $scale', (
      tester,
    ) async {
      final house = cardHouse(
        city: 'msk',
        photo: featuredHouses.first.photo,
        year: 'STALE',
        facts: const {
          'years': BuildingFact(
            value: '1902–1904',
            confidence: BuildingFactConfidence.sourceReported,
          ),
        },
      );
      await showCard(tester, house, width: width, dark: dark, textScale: scale);
      final card = find.byType(Card);
      final photo = find.byKey(const ValueKey('classic-discovery-photo'));
      final size = tester.getSize(photo);
      expect(size.height, closeTo((size.width * .75).clamp(0, 320), 1));
      expect(tester.getSize(card).width, lessThanOrEqualTo(560));
      final title = tester.widget<Text>(find.text(longName));
      final address = tester.widget<Text>(find.text(longAddress));
      final theme = Theme.of(tester.element(find.text(longName)));
      expect(title.maxLines, 2);
      expect(address.maxLines, 2);
      expect(title.style?.color, theme.colorScheme.onSurface);
      expect(address.style?.color, theme.colorScheme.onSurfaceVariant);
      expect(find.text('1902–1904'), findsOneWidget);
      expect(find.text('STALE'), findsNothing);
      expect(find.byType(SourceReportedBadge), findsNothing);
      expect(find.text(sourceReportedLabel), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final city in ['samui', 'msk', 'bangkok']) {
    testWidgets('$city without photo is compact, unknown is not a source', (
      tester,
    ) async {
      final house = cardHouse(
        city: city,
        year: '9999',
        facts: const {
          'years': BuildingFact(),
          'name': BuildingFact(),
          'address': BuildingFact(),
        },
      );
      await showCard(tester, house, width: 320, dark: true, textScale: 1.0);
      expect(find.byType(HouseImage), findsNothing);
      expect(find.text('Фото пока нет'), findsOneWidget);
      expect(find.text('9999'), findsNothing);
      expect(find.byType(SourceReportedBadge), findsNothing);
      expect(find.byType(AiFoundBadge), findsNothing);
      expect(tester.getSize(find.byType(Card)).height, lessThan(220));
      expect(tester.takeException(), isNull);
    });
  }

  test('Canonical dates preserve accepted values and hide conflicts', () {
    expect(
      discoveryYear(
        cardHouse(
          year: '8888',
          facts: const {
            'years': BuildingFact(
              confidence: BuildingFactConfidence.conflict,
              conflict: true,
            ),
          },
        ),
      ),
      isEmpty,
    );
    expect(
      discoveryYear(
        cardHouse(
          facts: const {
            'years': BuildingFact(
              value: '1910',
              confidence: BuildingFactConfidence.verified,
              conflict: true,
            ),
          },
        ),
      ),
      isEmpty,
    );
    expect(
      discoveryYear(
        cardHouse(
          year: 'STALE',
          facts: const {
            'years': BuildingFact(
              value: '1910',
              confidence: BuildingFactConfidence.aiFound,
            ),
          },
        ),
      ),
      '1910',
    );
  });

  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design loaded map selection survives a delayed replacement viewport',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'location.cities': json.encode(fixture.catalog),
          'location.city': 'samui',
        });
        const oldId = fixture.featureId;
        const newId = 'samui-osm-way-99999';
        final requests = <http.Request>[];
        final delayed = Completer<http.Response>();
        var hold = false;
        var mapCalls = 0;
        await http.runWithClient(
          () async {
            await launch(
              tester,
              width: design == 'glass' ? 320 : 390,
              loadCities: true,
            );
            final bar = design == 'glass'
                ? find.byType(GlassTabBar)
                : find.byType(BottomNavigationBar);
            await tester.tap(
              find.descendant(of: bar, matching: find.text('Карта')),
            );
            await tester.pumpAndSettle();
            final controller = tester
                .widget<FlutterMap>(find.byType(FlutterMap))
                .mapController!;
            controller.move(const LatLng(9.46582285, 100.0453893), 18);
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pumpAndSettle();
            final before = mapCalls;
            await tester.tap(find.byKey(const ValueKey('map-information-filter')));
            await tester.pumpAndSettle();
            final open = find.byKey(const ValueKey('map-loaded-objects'));
            await tester.scrollUntilVisible(open,80,scrollable:find.descendant(of:find.byKey(const ValueKey('map-filter-sheet-body')),matching:find.byType(Scrollable)));
            await tester.pumpAndSettle();
            // A small pan schedules a new request after 300ms. Open the existing
            // visible list before that debounce expires.
            hold = true;
            // The map retains viewports across test cases. Choose distinct
            // replacement coordinates for each design so the cache cannot
            // accidentally satisfy this deliberately delayed request.
            final replacement = design == 'glass'
                ? const LatLng(9.505, 100.055)
                : const LatLng(9.515, 100.065);
            controller.move(replacement, 18);
            await tester.tap(open);
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pumpAndSettle();
            final oldRow = find.byKey(const ValueKey('map-list-$oldId'));
            expect(oldRow, findsOneWidget);
            expect(mapCalls, greaterThan(before));
            final asked = mapCalls;
            delayed.complete(
              fixture.jsonResponse(
                mapPage(
                  mapPoint(
                    newId,
                    'Replacement viewport fixture',
                    replacement.longitude,
                    replacement.latitude,
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(oldRow, findsOneWidget);
            expect(find.byKey(const ValueKey('map-list-$newId')), findsNothing);
            await tester.tap(oldRow);
            await tester.pumpAndSettle();
            expect(tester.widget<Text>(find.byKey(const ValueKey('map-building-title'))).data, 'Old snapshot fixture');
            expect(find.byKey(const ValueKey('map-preview-details')), findsOneWidget);
            expect(
              find.byKey(const ValueKey('map-loaded-objects-list')),
              findsNothing,
            );
            expect(mapCalls, asked);
            expect(requests.where((r) => r.method == 'POST'), isEmpty);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            requests.add(r);
            if (r.url.path == '/v1/cities')
              return fixture.jsonResponse(fixture.catalog);
            if (r.url.path == '/v1/city/houses')
              return fixture.jsonResponse({'houses': [], 'total': 0});
            if (r.url.path == '/v1/map/features') {
              mapCalls++;
              if (hold) return delayed.future;
              return fixture.jsonResponse(
                mapPage(
                  mapPoint(
                    oldId,
                    'Old snapshot fixture',
                    100.0453893,
                    9.46582285,
                  ),
                ),
              );
            }
            return http.Response('', 404);
          }),
        );
      },
    );

    testWidgets(
      '$design loaded map list restores its offset only for the same snapshot',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'location.cities': json.encode(fixture.catalog),
          'location.city': 'samui',
        });
        final requests = <http.Request>[];
        var replacement = false;
        String id(int i) => 'samui-osm-way-${1000000000 + i}';
        String name(int i) => 'Fixture ${i.toString().padLeft(2, '0')}';
        int mapCalls() =>
            requests.where((r) => r.url.path == '/v1/map/features').length;
        final initial = design == 'glass'
            ? const LatLng(9.461, 100.041)
            : const LatLng(9.463, 100.043);
        final shifted = design == 'glass'
            ? const LatLng(9.503, 100.053)
            : const LatLng(9.513, 100.063);
        await http.runWithClient(
          () async {
            await launch(
              tester,
              width: design == 'glass' ? 320 : 390,
              loadCities: true,
            );
            final bar = design == 'glass'
                ? find.byType(GlassTabBar)
                : find.byType(BottomNavigationBar);
            await tester.tap(
              find.descendant(of: bar, matching: find.text('Карта')),
            );
            await tester.pumpAndSettle();
            MapController controller() => tester
                .widget<FlutterMap>(find.byType(FlutterMap))
                .mapController!;
            controller().move(initial, 18);
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pumpAndSettle();
            final before = mapCalls();
            final open = find.byKey(const ValueKey('map-loaded-objects'));
            final list = find.byKey(const ValueKey('map-loaded-objects-list'));
            ScrollController scroll() =>
                tester.widget<ListView>(list).controller!;
            Future<void> showList() async {
              await tester.tap(find.byKey(const ValueKey('map-information-filter')));
              await tester.pumpAndSettle();
              await tester.scrollUntilVisible(open,80,scrollable:find.descendant(of:find.byKey(const ValueKey('map-filter-sheet-body')),matching:find.byType(Scrollable)));
            await tester.pumpAndSettle();
              await tester.tap(open);
              await tester.pumpAndSettle();
              expect(list, findsOneWidget);
            }

            Future<void> closeList() async {
              Navigator.of(tester.element(list)).pop();
              await tester.pumpAndSettle();
            }

            await showList();
            final target = find.byKey(ValueKey('map-list-${id(25)}'));
            await tester.scrollUntilVisible(
              target,
              350,
              scrollable: find.descendant(
                of: list,
                matching: find.byType(Scrollable),
              ),
            );
            await tester.ensureVisible(target);
            await tester.pumpAndSettle();
            final offset = scroll().offset;
            expect(offset, greaterThan(300));
            // Real list selection -> exact partial read -> same root full sheet -> Back.
            await tester.tap(target);
            await tester.pumpAndSettle();
            expect(tester.widget<Text>(find.byKey(const ValueKey('map-building-title'))).data, name(25));
            await tester.tap(find.byKey(const ValueKey('map-preview-details')));
            await tester.pumpAndSettle();
            final card = find.byType(
              design == 'glass' ? GlassHousePage : HousePage,
            );
            expect(card, findsOneWidget);
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            // The full screen returns to the card over the map first.
            expect(find.byKey(const ValueKey('map-building-title')).hitTestable(), findsOneWidget);
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            expect(card,findsNothing);
            expect(find.byType(CityMapPage),findsOneWidget);
            expect(controller().camera.center, initial);
            await showList();
            expect(scroll().offset, closeTo(offset, 1));
            expect(mapCalls(), before);
            await closeList();
            replacement = true;
            controller().move(shifted, 18);
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pumpAndSettle();
            expect(mapCalls(), greaterThan(before));
            await showList();
            expect(scroll().offset, 0);
            expect(find.text('Replacement 00'), findsOneWidget);
            scroll().jumpTo(500);
            await tester.pumpAndSettle();
            expect(scroll().offset, greaterThan(0));
            await closeList();
            // City switch destroys the old view and must not restore its offset.
            final cities = tester
                .element(find.byType(CityMapPage))
                .read<CityCubit>();
            await cities.choose(City.spb);
            await tester.pumpAndSettle();
            expect(list, findsNothing);
            await cities.choose(
              cities.cities.firstWhere((city) => city.id == 'samui'),
            );
            await tester.pumpAndSettle();
            // The new map's onMapReady schedules its initial read at mount.
            // Let that first frame happen before advancing the debounce.
            if (find.byType(CityMapPage).evaluate().isEmpty) {
              await tester.tap(
                find.descendant(of: bar, matching: find.text('Карта')),
              );
              await tester.pumpAndSettle();
            }
            expect(
              tester.widget<CityMapPage>(find.byType(CityMapPage)).city.id,
              'samui',
            );
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pumpAndSettle();
            await showList();
            expect(scroll().offset, 0);
            expect(find.text('Replacement 00'), findsOneWidget);
            expect(requests.where((r) => r.method == 'POST'), isEmpty);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            requests.add(r);
            final path = r.url.path;
            if (path == '/v1/cities')
              return fixture.jsonResponse(fixture.catalog);
            if (path == '/v1/city/houses')
              return fixture.jsonResponse({'houses': [], 'total': 0});
            if (path == '/v1/map/features') {
              final samui = r.url.queryParameters['city'] == 'samui';
              final center = replacement ? shifted : initial;
              return fixture.jsonResponse({
                'type': 'FeatureCollection',
                'features': [
                  if (samui)
                    for (var i = 0; i < 40; i++)
                      mapPoint(
                        id(i),
                        replacement
                            ? 'Replacement ${i.toString().padLeft(2, '0')}'
                            : name(i),
                        center.longitude,
                        // The selected row is already above the half sheet;
                        // the same viewport/list snapshot must survive return.
                        center.latitude + (i == 25 ? .0007 : 0),
                      ),
                ],
                'truncated': false,
              });
            }
            if (path == '/v1/feature/${id(25)}') {
              return fixture.jsonResponse({
                'id': id(25),
                'city': 'samui',
                'status': 'metadata_only',
                'name': name(25),
                'lat': initial.latitude,
                'lon': initial.longitude,
                'sources': [],
              });
            }
            return http.Response('', 404);
          }),
        );
      },
    );

    testWidgets(
      '$design nearby section shows unknown location on a successful empty response',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
        });
        final sample = const HouseData(
          name: 'Unknown location fixture',
          address: 'Fixture address',
        );
        var nearbyReads = 0;
        final requests = <http.Request>[];
        await http.runWithClient(
          () async {
            await launch(tester, width: design == 'glass' ? 320 : 390);
            final context = tester.element(
              find.text(featuredHouses.first.name).first,
            );
            if (design == 'glass') {
              unawaited(GlassHousePage.open(context, sample));
            } else {
              unawaited(
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => HousePage(houseData: sample),
                  ),
                ),
              );
            }
            await tester.pumpAndSettle();
            final jump = find.byKey(const ValueKey('house-jump-nearby'));
            expect(jump, findsNothing);
            await revealBuildingFact(tester, find.text('Местоположение пока неизвестно.'));
            expect(
              find.text('Местоположение пока неизвестно.').hitTestable(),
              findsOneWidget,
            );
            expect(find.byType(HouseMap), findsNothing);
            expect(
              find.textContaining('Не удалось загрузить соседние здания'),
              findsNothing,
            );
            expect(nearbyReads, 1);
            expect(requests.where((r) => r.method == 'POST'), isEmpty);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            requests.add(r);
            if (r.url.path == '/v1/house/nearby') {
              nearbyReads++;
              return fixture.jsonResponse({
                'house': {'r_name': sample.name, 'r_adress': sample.address},
                'nearby': [],
              });
            }
            return http.Response('', 404);
          }),
        );
      },
    );
  }
}
