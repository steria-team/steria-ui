import 'dart:math' as math;
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/ui/widgets/steria_sheet.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/feature_house_loader.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/city_sheet_shell.dart';
import 'package:steriaf/ui/widgets/map_building_sheet.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';

import 'launch.dart';

const samui = {
  'id': 'samui',
  'name': 'Самуи',
  'lat': 9.512,
  'lon': 100.005,
  'zoom': 12,
  'bounds': [99.89, 9.4, 100.13, 9.62],
  'footprints': true,
};
final catalog = {
  'cities': [City.spb.toJson(), samui],
};
const featureId = 'samui-osm-way-1144600396';
http.Response jsonResponse(Object value) => http.Response.bytes(
  utf8.encode(json.encode(value)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design: map is a bottom tab, viewport and city survive switching and fallback',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'location.cities': json.encode(catalog),
        });
        final requests = <http.Request>[];
        await http.runWithClient(
          () async {
            await launch(
              tester,
              width: design == 'glass' ? 390 : 600,
              loadCities: true,
            );
            Finder bar() => design == 'glass'
                ? find.byType(GlassTabBar)
                : find.byType(BottomNavigationBar);
            Finder tab(String label) =>
                find.descendant(of: bar(), matching: find.text(label));
            expect(tab('Карта'), findsOneWidget);
            List<String> tabs() => design == 'glass'
                ? tester
                      .widget<GlassTabBar>(bar())
                      .tabs
                      .map((t) => t.label)
                      .toList()
                : tester
                      .widget<BottomNavigationBar>(bar())
                      .items
                      .map((t) => t.label!)
                      .toList();
            expect(tabs(), ['Поиск', 'Карта', 'Настройки']);
            expect(find.byType(CityMapPage), findsNothing);
            await tester.tap(tab('Карта'));
            await tester.pumpAndSettle();
            expect(find.byType(CityMapPage), findsOneWidget);
            final attribution = find.text('© OpenStreetMap');
            expect(
              tester.getBottomLeft(attribution).dy,
              lessThan(tester.getTopLeft(bar()).dy),
            );
            expect(find.byType(BackButton), findsNothing);
            expect(find.byTooltip('Назад'), findsNothing);
            final citySelector = find.byKey(const ValueKey('city-selector'));
            expect(citySelector, findsOneWidget);
            await tester.tap(citySelector);
            await tester.pumpAndSettle();
            await tester.tap(find.text('Самуи').last);
            await tester.pumpAndSettle();
            expect(
              tester.widget<CityMapPage>(find.byType(CityMapPage)).city.id,
              'samui',
            );
            MapController controller() => tester
                .widget<FlutterMap>(find.descendant(of:find.byType(CityMapPage), matching:find.byType(FlutterMap)))
                .mapController!;
            final point = const LatLng(9.46582285, 100.0453893);
            TileProvider provider() =>
                tester.widget<TileLayer>(find.byType(TileLayer)).tileProvider;
            final initialProvider = provider();
            controller().move(point, 13);
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pumpAndSettle();
            final overview = tester.widget<FlutterMap>(find.byType(FlutterMap));
            controller().move(const LatLng(9.50, 100.045), 13);
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pumpAndSettle();
            expect(tester.widget<FlutterMap>(find.byType(FlutterMap)), same(overview));
            controller().move(point, 18);
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pumpAndSettle();
            expect(provider(), same(initialProvider));
            expect(controller().camera.zoom, 18);
            final zoom = controller().camera.zoom;
            final initialCenter = controller().camera.center;
            // Map stays mounted: partial is GET-only and full card reuses the same exact read.
            final originalController=controller();
            final session=CitySheetScope.maybeOf(tester.element(find.byType(CityMapPage)))!.coordinator.building!;
            Iterable<http.Request> reads()=>requests.where((r)=>r.url.path=='/v1/feature/$featureId');
            await tester.tap(find.byKey(const ValueKey('feature-$featureId')));
            await tester.pump(const Duration(milliseconds:150));
            await tester.pumpAndSettle();
            expect(reads(),hasLength(1));
            expect(reads().single.method,'GET');
            expect(reads().single.url.queryParameters['city'],'samui');
            expect(find.byType(FeatureHouseLoader),findsNothing);
            expect(find.byType(HousePicture),findsNothing);
            expect(session.current!.settled.value,isFalse);
            expect(requests.where((r)=>r.method=='POST'||r.url.path.startsWith('/v1/photo/')||r.url.path.startsWith('/v1/illustration/')),isEmpty);
            expect(find.text('Bonny hotel'), findsWidgets);
            final center = controller().camera.center;
            // The selected building was at the map centre; this may be
            // occluded by the half preview and its corrected camera persists.
            expect(controller().camera.zoom, zoom);
            expect(center.longitude, closeTo(initialCenter.longitude, .00001));
            await tester.tap(find.byKey(const ValueKey('map-preview-details')));
            await tester.pumpAndSettle();
            final details = design == 'glass'
                ? find.byType(GlassHousePage)
                : find.byType(HousePage);
            expect(details, findsOneWidget);
            expect(find.byType(FeatureHouseLoader), findsOneWidget);
            expect(find.byType(CityMapPage),findsOneWidget);
            expect(controller(),same(originalController));
            expect(session.current!.settled.value,isTrue);
            expect(reads(),hasLength(1));
            expect(tab('Поиск').hitTestable(),findsNothing);
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
            expect(session.active,isTrue);
            expect(session.sheet.detent,SteriaSheetDetent.medium);
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
            expect(session.active,isFalse);
            expect(find.byType(MapBuildingSheetHost),findsNothing);
            expect(tab('Поиск').hitTestable(),findsOneWidget);
            expect(controller().camera.zoom, zoom);
            expect(controller().camera.center, center);
            await tester.tap(tab('Поиск'));
            await tester.pumpAndSettle();
            expect(find.byType(CityMapPage), findsNothing);
            expect(find.text('Самуи'), findsOneWidget);
            await tester.tap(tab('Карта'));
            await tester.pumpAndSettle();
            expect(controller().camera.zoom, zoom);
            expect(controller().camera.center, center);
            if (design == 'glass') {
              tester.view.physicalSize = const Size(844, 390);
              await tester.pump(const Duration(milliseconds: 350));
              await tester.pumpAndSettle();
              final zoomIn = tester.getRect(
                find.byKey(const ValueKey('map-zoom-in')),
              );
              final zoomOut = tester.getRect(
                find.byKey(const ValueKey('map-zoom-out')),
              );
              final attribution = tester.getRect(find.text('© OpenStreetMap'));
              expect(zoomIn.center.dy, closeTo(zoomOut.center.dy, 1));
              expect(attribution.right, lessThan(math.min(zoomIn.left, zoomOut.left)));
              expect(attribution.bottom, lessThan(tester.getTopLeft(bar()).dy));
              tester.view.physicalSize = const Size(390, 844);
              await tester.pump(const Duration(milliseconds: 350));
              await tester.pumpAndSettle();
            }
            // Turn off remotely while the map is active; destination resets to search.
            final context = tester.element(find.byType(CityMapPage));
            final cities = context.read<CityCubit>();
            final nav = context.read<NavigatorBloc>();
            await cities.setEnabled(false);
            await tester.pumpAndSettle();
            expect(tabs(), ['Поиск', 'Настройки']);
            expect(nav.state, SteriaDestination.search);
            expect(find.byType(CityMapPage), findsNothing);
            expect(find.text('Здания Петербурга'), findsOneWidget);
            await tester.tap(tab('Настройки'));
            await tester.pumpAndSettle();
            expect(nav.state, SteriaDestination.settings);
            await cities.setEnabled(true);
            await tester.pumpAndSettle();
            expect(tabs(), ['Поиск', 'Карта', 'Настройки']);
            expect(nav.state, SteriaDestination.settings);
            await tester.tap(tab('Карта'));
            await tester.pumpAndSettle();
            expect(controller().camera.zoom, zoom);
            expect(controller().camera.center, center);
            expect(requests.where((r) => r.method == 'POST'), isEmpty);
          },
          () => MockClient((r) async {
            requests.add(r);
            if (r.url.path == '/v1/cities') return jsonResponse(catalog);
            if (r.url.path == '/v1/map/features')
              return jsonResponse({
                'type': 'FeatureCollection',
                'features': r.url.queryParameters['city'] == 'samui'
                    ? [
                        {
                          'type': 'Feature',
                          'id': featureId,
                          'geometry': {
                            'type': 'Point',
                            'coordinates': [100.0453893, 9.46582285],
                          },
                          'properties': {
                            'name': 'Bonny hotel',
                            'source': 'OpenStreetMap',
                            'has_info': false,
                          },
                        },
                      ]
                    : [],
                'truncated': false,
              });
            if (r.url.path == '/v1/feature/$featureId')
              return jsonResponse({
                'id': featureId,
                'city': 'samui',
                'status': 'metadata_only',
                'name': 'Bonny hotel',
                'lat': 9.46582285,
                'lon': 100.0453893,
                'sources': [],
              });
            return http.Response('', 404);
          }),
        );
      },
    );
  }
}
