import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/ui/glass/glass_house_morph.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/widgets/house_map.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';

import 'launch.dart';
import 'building_detail_navigation.dart';
import 'map_tab_test.dart' as fixture;
import 'city_photo_parity_test.dart' as photo;
import 'metropolises_test.dart' as metro;

Map<String, dynamic> point(String id, String name, String address, bool info) =>
    {
      'type': 'Feature',
      'id': id,
      'geometry': {
        'type': 'Point',
        'coordinates': [100.0453893, 9.46582285],
      },
      'properties': {
        'name': name,
        'address': address,
        'source': 'OpenStreetMap',
        'has_info': info,
        'has_meaningful_info': info,
      },
    };

void main() {
  for (final (width, textScale, dark) in [
    (320.0, 1.0, false),
    (390.0, 1.0, true),
    (390.0, 2.0, true),
    (1000.0, 1.0, false),
  ]) {
    testWidgets(
      'Glass discovery photo bounds $width / $textScale / dark $dark',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': 'glass',
          'appearance.animations': false,
          'appearance.themeMode': dark ? 'dark' : 'light',
        });
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await launch(tester, width: width);
        final photo = find.byKey(const ValueKey('discover-card-photo')).first;
        final size = tester.getSize(photo);
        expect(size.height, closeTo((size.width * .75).clamp(0, 320), 1));
        final title = find.byWidgetPredicate(
          (w) =>
              w is GlassHouseMorphText &&
              w.part == 'title' &&
              w.text == featuredHouses.first.name,
        );
        expect(tester.widget<GlassHouseMorphText>(title).maxLines, 2);
        final titleRect = tester.getRect(title);
        if (textScale >= 2) {
          expect(
            titleRect.top,
            greaterThanOrEqualTo(tester.getRect(photo).bottom),
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design map list is a local snapshot, sorted and selects exact contour',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'appearance.themeMode': design == 'glass' ? 'dark' : 'light',
          'location.cities': json.encode(fixture.catalog),
          'location.city': 'samui',
        });
        final requests = <http.Request>[];
        const named = fixture.featureId;
        const addressed = 'samui-osm-way-1144600397';
        const unnamed = 'samui-osm-way-1144600398';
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
            final map = find.byType(FlutterMap);
            final controller = tester.widget<FlutterMap>(map).mapController!;
            controller.move(const LatLng(9.46582285, 100.0453893), 18);
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pumpAndSettle();
            final before = requests
                .where((r) => r.url.path == '/v1/map/features')
                .length;
            await tester.tap(find.byKey(const ValueKey('map-information-filter')));
            await tester.pumpAndSettle();
            final open = find.byKey(const ValueKey('map-loaded-objects'));
            await tester.scrollUntilVisible(open,80,scrollable:find.descendant(of:find.byKey(const ValueKey('map-filter-sheet-body')),matching:find.byType(Scrollable)));
            await tester.pumpAndSettle();
            await tester.tap(open);
            await tester.pumpAndSettle();
            final list = find.byKey(const ValueKey('map-loaded-objects-list'));
            expect(list, findsOneWidget);
            expect(
              find.textContaining('Загружено: 3. Список неполный'),
              findsOneWidget,
            );
            Finder row(String id) => find.byKey(ValueKey('map-list-$id'));
            expect(
              tester.getTopLeft(row(named)).dy,
              lessThan(tester.getTopLeft(row(addressed)).dy),
            );
            expect(
              tester.getTopLeft(row(addressed)).dy,
              lessThan(tester.getTopLeft(row(unnamed)).dy),
            );
            expect(
              find.descendant(
                of: row(named),
                matching: find.textContaining('Есть сведения'),
              ),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: row(unnamed),
                matching: find.text('Здание без названия'),
              ),
              findsOneWidget,
            );
            expect(
              requests.where((r) => r.url.path == '/v1/map/features'),
              hasLength(before),
            );
            expect(requests.where((r) => r.method == 'POST'), isEmpty);
            // The sheet's real downward gesture closes it without a request.
            await tester.drag(
              find.byKey(const ValueKey('steria-sheet-handle')).hitTestable().first,
              const Offset(0, 220),
            );
            await tester.pumpAndSettle();
            expect(list, findsNothing);
            expect(
              requests.where((r) => r.url.path == '/v1/map/features'),
              hasLength(before),
            );
            await tester.tap(find.byKey(const ValueKey('map-information-filter')));
            await tester.pumpAndSettle();
            await tester.scrollUntilVisible(open,80,scrollable:find.descendant(of:find.byKey(const ValueKey('map-filter-sheet-body')),matching:find.byType(Scrollable)));
            await tester.pumpAndSettle();
            await tester.tap(open);
            await tester.pumpAndSettle();
            final oldCenter = controller.camera.center;
            await tester.tap(row(named));
            await tester.pumpAndSettle();
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pumpAndSettle();
            expect(list, findsNothing);
            expect(find.byKey(const ValueKey('map-preview-details')), findsOneWidget);
            expect(tester.widget<Text>(find.byKey(const ValueKey('map-building-title'))).data, 'Named fixture');
            expect(
              requests.where((r) => r.url.path == '/v1/map/features').length,
              inInclusiveRange(before, before + (controller.camera.center == oldCenter ? 0 : 1)),
            );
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
              return fixture.jsonResponse({
                'type': 'FeatureCollection',
                'features': [
                  point(unnamed, '', '', false),
                  point(addressed, '', 'Fixture address 2', false),
                  point(named, 'Named fixture', 'Fixture address 1', true),
                ],
                'truncated': true,
              });
            }
            return http.Response('', 404);
          }),
        );
      },
    );
  }

  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design local feed filters are loaded-only and preserve pagination',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'location.cities': json.encode(photo.catalog()),
          'location.city': 'msk',
        });
        final requests = <http.Request>[];
        final first = metro.id('msk');
        const second = 'msk-osm-way-222';
        const third = 'msk-osm-way-333';
        final firstHouse = {
          ...photo.house('msk', photo: true),
          'r_name': 'Photo fixture',
        };
        final secondHouse = {
          ...photo.house('msk', id: second),
          'r_name': 'Facts fixture',
        };
        final thirdHouse = {
          ...photo.house('msk', id: third),
          'r_name': 'Unresearched fixture',
          'r_years_string': '9999',
          'building_facts': {
            'name': {
              'value': 'Unresearched fixture',
              'confidence': 'source_reported',
            },
            'years': {'confidence': 'unknown'},
            'purpose': {'confidence': 'unknown'},
            'architect': {'confidence': 'unknown'},
            'style': {'confidence': 'unknown'},
          },
        };
        final page2 = Completer<http.Response>();
        final calls = () =>
            requests.where((r) => r.url.path == '/v1/city/houses').length;
        await http.runWithClient(
          () async {
            await launch(
              tester,
              width: design == 'glass' ? 320 : 390,
              loadCities: true,
            );
            final count = find.byKey(const ValueKey('feed-filter-count'));
            await tester.ensureVisible(count);
            await tester.pumpAndSettle();
            expect(find.text('Показано 3 из 3 загруженных'), findsOneWidget);
            if (design == 'glass') {
              final card = find.byKey(ValueKey('feed-house-msk-$first'));
              final image = find.descendant(
                of: card,
                matching: find.byKey(const ValueKey('discover-card-photo')),
              );
              final status = find.descendant(
                of: card,
                matching: find.byType(SourceReportedBadge),
              );
              expect(image, findsOneWidget);
              expect(status, findsNothing);
              expect(find.text('9999'), findsNothing);
            }
            final initial = calls();
            final keys = ['photo', 'facts', 'all'];
            final expected = [
              'Показано 1 из 3 загруженных',
              'Показано 2 из 3 загруженных',
              'Показано 3 из 3 загруженных',
            ];
            for (var i = 0; i < keys.length; i++) {
              final filter = find.byKey(ValueKey('feed-filter-${keys[i]}'));
              await tester.ensureVisible(filter);
              await tester.pumpAndSettle();
              await tester.tap(filter);
              await tester.pump();
              // Count changes in the same first frame as the local projection,
              // not after a fade or a new server response.
              expect(find.text(expected[i]), findsOneWidget);
              expect(calls(), initial);
              await tester.pumpAndSettle();
              expect(
                find.text(expected[i]),
                findsOneWidget,
                reason: tester.widget<Text>(count).data,
              );
              expect(calls(), initial);
              expect(requests.where((r) => r.method == 'POST'), isEmpty);
            }
            final more = find.byKey(const ValueKey('msk-more'));
            await tester.scrollUntilVisible(
              more,
              200,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.ensureVisible(more);
            await tester.pumpAndSettle();
            final beforeTap = tester.getRect(more);
            await tester.tap(more);
            await tester.pump();
            expect(calls(), initial + 1);
            expect(tester.widget<TextButton>(more).onPressed, isNull);
            expect(find.text('Загружаю ещё…'), findsOneWidget);
            expect(tester.getRect(more).top, closeTo(beforeTap.top, 1));
            await tester.tap(more); await tester.pump();
            expect(calls(), initial + 1);
            page2.complete(fixture.jsonResponse({'houses': [], 'total': 3}));
            await tester.pumpAndSettle();
            expect(calls(), initial + 1);
            expect(
              requests
                  .where((r) => r.url.path == '/v1/city/houses')
                  .last
                  .url
                  .queryParameters['offset'],
              '3',
            );
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            requests.add(r);
            if (r.url.path == '/v1/cities')
              return fixture.jsonResponse(photo.catalog());
            if (r.url.path == '/v1/city/houses') {
              if (r.url.queryParameters['offset'] == '3')
                return page2.future;
              return fixture.jsonResponse({
                'houses': [firstHouse, secondHouse, thirdHouse],
                'total': 4,
                'next_offset': 3,
              });
            }
            return http.Response('', 404);
          }),
        );
      },
    );

    testWidgets(
      '$design nearby section reuses its existing content and one read',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
        });
        var reads = 0;
        await http.runWithClient(
          () async {
            await launch(tester, width: design == 'glass' ? 320 : 390);
            await tester.tap(find.text(featuredHouses.first.name).first);
            await tester.pumpAndSettle();
            final jump = find.byKey(const ValueKey('house-jump-nearby'));
            expect(jump, findsNothing);
            await revealBuildingFact(tester, find.byType(HouseMap));
            expect(find.byType(HouseMap).hitTestable(), findsOneWidget);
            expect(find.text('Расстояния по прямой'), findsOneWidget);
            expect(reads, 1);
            await revealBuildingFact(tester, find.byKey(const ValueKey('building-primary-year')));
            await revealBuildingFact(tester, find.byType(HouseMap));
            expect(reads, 1);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            if (r.url.path == '/v1/house/nearby') {
              reads++;
              return fixture.jsonResponse({
                'house': {
                  'r_name': featuredHouses.first.name,
                  'r_adress': featuredHouses.first.address,
                  'lat': 59.934087,
                  'lon': 30.306124,
                },
                'nearby': [
                  {
                    'r_name': 'Nearby fixture',
                    'r_adress': 'Fixture address 1',
                    'lat': 59.934487,
                    'lon': 30.3065,
                    'distance_m': 45,
                  },
                ],
              });
            }
            return http.Response('', 404);
          }),
        );
      },
    );
  }
}
