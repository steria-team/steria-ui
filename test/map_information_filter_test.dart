import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:steriaf/ui/widgets/map_contour_layer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/city_controls.dart';
import 'package:steriaf/ui/widgets/map_basemap.dart';

import 'launch.dart';
import 'map_tab_test.dart' as fixture;

Map<String, dynamic> _feature(int i, Object? flag, {bool marker = false}) {
  final x = 100.04538 + (i - 3) * .00004;
  final y = 9.46582;
  return {
    'type': 'Feature',
    'id': 'samui-osm-way-${1144600396 + i}',
    'properties': {
      'name': 'Дом $i', 'address': 'Адрес $i', 'source': 'OpenStreetMap',
      'has_info': true, // deliberately not authoritative
      if (flag != null) 'has_meaningful_info': flag,
    },
    'geometry': marker
      ? {'type': 'Point', 'coordinates': [x, y]}
      : {'type': 'Polygon', 'coordinates': [[
        [x-.00001, y-.00001], [x+.00001, y-.00001],
        [x+.00001, y+.00001], [x-.00001, y+.00001], [x-.00001, y-.00001],
      ]]},
  };
}

class _MapCreditLauncher extends UrlLauncherPlatform {
  final urls = <String>[];
  @override LinkDelegate? get linkDelegate => null;
  @override Future<bool> launchUrl(String url, LaunchOptions options) async { urls.add(url); return true; }
}

void main() {
  test('new canonical info flag is strictly typed; old flag never classifies', () {
    expect(CityFeature.fromJson(_feature(0, true)).hasMeaningfulInfo, isTrue);
    expect(CityFeature.fromJson(_feature(0, false)).hasMeaningfulInfo, isFalse);
    expect(CityFeature.fromJson(_feature(0, null)).hasMeaningfulInfo, isNull);
    expect(CityFeature.fromJson(_feature(0, 'true')).hasMeaningfulInfo, isNull);
  });

  for (final design in ['glass', 'classic']) {
    testWidgets('$design NYC 320 vector credits never cover coverage or zoom controls', (tester) async {
      final catalog = {'cities': [City.spb.toJson(), {
        'id': 'nyc', 'name': 'Нью-Йорк', 'lat': 40.75, 'lon': -73.98,
        'zoom': 16, 'bounds': [-74.1, 40.6, -73.8, 40.9],
        'footprints': true, 'snapshot': '2026-12-29T00:00:00Z',
        'building_count': 100,
      }]};
      SharedPreferences.setMockInitialValues({
        'appearance.design': design, 'appearance.animations': false,
        'appearance.mapStyle': 'paper', 'location.cities': json.encode(catalog),
        'location.city': 'nyc',
      });
      await http.runWithClient(() async {
        await launch(tester, width: 320, loadCities: true, wrap: (child) =>
          MapBasemapSources(loader: (_) async => vt.Style(
            theme: const vt.ThemeReader().read({'version':8,'layers':[]}),
            providers: vt.TileProviders({'o':vt.MemoryVectorTileProvider(tiles:{})}),
          ), child: child));
        final bar = design == 'glass' ? find.byType(GlassTabBar) : find.byType(BottomNavigationBar);
        await tester.tap(find.descendant(of: bar, matching: find.text('Карта')));
        await tester.pump();
        for (var i = 0; i < 12; i++) await tester.pump(const Duration(milliseconds: 250));
        expect(tester.widget<CityMapPage>(find.byType(CityMapPage)).city.id, 'nyc');
        expect(find.byType(vt.VectorTileLayer), findsOneWidget);
        final controls = ['map-city-coverage', 'map-zoom-in', 'map-zoom-out'];
        final credits = ['map-credit-nyc', 'map-credit-openfreemap',
          'map-credit-openmaptiles', 'map-credit-osm'];
        for (final c in controls) {
          final target = find.byKey(ValueKey(c));
          expect(target.hitTestable(), findsOneWidget);
          expect(tester.getSize(target).height, greaterThanOrEqualTo(44), reason: c);
          expect(tester.getSize(target).width, greaterThanOrEqualTo(44), reason: c);
          for (final a in credits) {
            final credit = find.byKey(ValueKey(a));
            expect(credit.hitTestable(), findsOneWidget);
            expect(tester.getSize(credit).height, greaterThanOrEqualTo(44), reason: a);
            expect(tester.getSize(credit).width, greaterThanOrEqualTo(44), reason: a);
            expect(tester.getRect(target).overlaps(tester.getRect(credit)), isFalse,
              reason: '$c must stay above $a');
          }
        }
        await tester.tap(find.byKey(const ValueKey('map-city-coverage')));
        await tester.pumpAndSettle();
        expect(find.byType(CityAdditionalInformation), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.drag(find.byKey(const ValueKey('map-city-coverage-scroll')), const Offset(0, -500));
        await tester.pumpAndSettle();
        expect(find.text('Условия использования').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, () => MockClient((r) async {
        if (r.url.path == '/v1/cities') return fixture.jsonResponse(catalog);
        if (r.url.path == '/v1/city/houses') return fixture.jsonResponse({'houses':[], 'total':0});
        if (r.url.path == '/v1/map/features') return fixture.jsonResponse({'features':[]});
        return http.Response('', 404);
      }));
    });
  }

  for (final (design, width, dark) in [
    ('glass', 320.0, true), ('glass', 390.0, false),
    ('classic', 320.0, false), ('classic', 390.0, true),
  ]) {
    testWidgets('$design $width dark=$dark map filter local, both geometry types, keyboard labels, exact selection and city reset', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design, 'appearance.animations': false,
        'appearance.themeMode': dark ? 'dark' : 'light',
        'location.cities': json.encode(fixture.catalog), 'location.city': 'samui',
      });
      final calls = <http.Request>[];
      Completer<http.Response>? pendingRefresh;
      var canonicalChanged = false;
      http.Response viewport(String? city) => fixture.jsonResponse({
        'features': city == 'samui' ? [
          _feature(0,true), _feature(1,canonicalChanged), _feature(2,null),
          _feature(3,true,marker:true), _feature(4,false,marker:true),
          _feature(5,null,marker:true),
        ] : [],
      });
      await http.runWithClient(() async {
        await launch(tester, width: width, loadCities: true, wrap: (child) =>
          MapBasemapSources(loader: (asset) async {
            if(asset.contains('plan')) throw StateError('mock source unavailable');
            return vt.Style(
              theme: const vt.ThemeReader().read({'version':8,'layers':[]}),
              providers: vt.TileProviders({'o':vt.MemoryVectorTileProvider(tiles:{})}),
            );
          }, child: child));
        final bar = design == 'glass' ? find.byType(GlassTabBar) : find.byType(BottomNavigationBar);
        await tester.tap(find.descendant(of: bar, matching: find.text('Карта')));
        await tester.pumpAndSettle();
        final map = find.byType(FlutterMap);
        final controller = tester.widget<FlutterMap>(map).mapController!;
        controller.move(const LatLng(9.46582, 100.04538), 18);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        final originalZoom = controller.camera.zoom;
        final originalCenter = controller.camera.center;
        List<Polygon<String>> polygons() => tester.widget<MapContourLayer>(
          find.byType(MapContourLayer)).polygons;
        List<Marker> markers() => tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers;
        final rows = find.byKey(const ValueKey('map-loaded-objects-list'));
        final filter = find.byKey(const ValueKey('map-information-filter'));
        Future<void> apply(String choice) async {
          expect(filter.hitTestable(), findsOneWidget);
          await tester.tap(filter);
          await tester.pumpAndSettle();
          final menu = find.byKey(ValueKey('map-information-filter-$choice'));
          expect(menu.hitTestable(), findsOneWidget);
          await tester.tap(menu);
          await tester.pumpAndSettle();
        }
        final requestCount = calls.where((r) => r.url.path == '/v1/map/features').length;
        expect(polygons().length, 3);
        expect(markers().length, 3);
        expect(polygons().map((p) => p.borderColor).toSet(), hasLength(3));
        expect(polygons().map((p) => p.borderStrokeWidth).toSet(), hasLength(3));
        expect(find.text('Неизвестно'), findsOneWidget);
        expect(find.text('Без сведений'), findsOneWidget);
        await apply('withInfo');
        expect(polygons().single.hitValue, 'samui-osm-way-1144600396');
        expect(markers(), hasLength(1));
        expect(find.byKey(const ValueKey('feature-samui-osm-way-1144600399')), findsOneWidget);
        await apply('outlines');
        expect(polygons().single.hitValue, 'samui-osm-way-1144600397');
        expect(find.byKey(const ValueKey('feature-samui-osm-way-1144600400')), findsOneWidget);
        expect(find.byKey(const ValueKey('feature-samui-osm-way-1144600401')), findsNothing);
        expect(calls.where((r) => r.url.path == '/v1/map/features'), hasLength(requestCount));
        await tester.tap(find.byKey(const ValueKey('map-loaded-objects')));
        await tester.pumpAndSettle();
        expect(rows, findsOneWidget);
        expect(find.byKey(const ValueKey('map-list-samui-osm-way-1144600397')), findsOneWidget);
        expect(find.byKey(const ValueKey('map-list-samui-osm-way-1144600400')), findsOneWidget);
        expect(find.byKey(const ValueKey('map-list-samui-osm-way-1144600396')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('map-list-samui-osm-way-1144600397')));
        await tester.pumpAndSettle();
        expect(find.text('Дом 1'), findsOneWidget);
        expect(find.text('Подробнее'), findsOneWidget);
        final selectedCenter = controller.camera.center;
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(controller.camera.zoom, originalZoom);
        expect(controller.camera.center, selectedCenter);
        final afterSelectionReads = calls.where((r) => r.url.path == '/v1/map/features').length;
        expect(afterSelectionReads, inInclusiveRange(requestCount, requestCount + (selectedCenter == originalCenter ? 0 : 1)));
        await apply('all');
        expect(polygons(), hasLength(3));
        expect(markers(), hasLength(3));
        expect(calls.where((r) => r.url.path == '/v1/map/features'), hasLength(afterSelectionReads));
        expect(calls.where((r) => r.method != 'GET'), isEmpty);
        if (design == 'classic' && width == 320) {
          final city = tester.element(find.byType(CityMapPage)).read<CityCubit>();
          int mapReads() => calls.where((r) => r.url.path == '/v1/map/features').length;
          final before = mapReads();
          city.notifyFeedChanged(); // ordinary return is not a new fact
          city.notifyCommittedBuildingFacts('samui','samui-osm-way-99999999','unrelated');
          await tester.pump(const Duration(milliseconds: 350));
          expect(mapReads(), before);
          pendingRefresh = Completer<http.Response>();
          city.notifyCommittedBuildingFacts('samui','samui-osm-way-1144600397','r1');
          city.notifyCommittedBuildingFacts('samui','samui-osm-way-1144600397','r1');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(mapReads(), before + 1);
          expect(polygons(), hasLength(3)); // prior viewport retained
          expect(find.text('Загружаем объекты…'), findsOneWidget);
          city.notifyCommittedBuildingFacts('samui','samui-osm-way-1144600397','r2');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(mapReads(), before + 1); // no overlapping fact refresh
          pendingRefresh!.complete(viewport('samui'));
          pendingRefresh = null;
          canonicalChanged = true;
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pumpAndSettle();
          expect(mapReads(), before + 2);
          await apply('withInfo');
          expect(polygons().map((it)=>it.hitValue), contains('samui-osm-way-1144600397'));
          expect(polygons(), hasLength(2));
          expect(controller.camera.zoom, originalZoom);
          expect(controller.camera.center, selectedCenter);
          expect(calls.where((r) => r.method != 'GET'), isEmpty);
        }
        if (design == 'glass' && width == 390) {
          // The precise original corner must still be tappable even when
          // its visual contour is rounded. Tiles are all mocked below.
          await apply('outlines');
          final beforeStyleReads = calls.where((r) => r.url.path == '/v1/map/features').length;
          final beforeStyleCenter = controller.camera.center;
          final beforeStyleZoom = controller.camera.zoom;
          final originalRing = List<LatLng>.of(polygons().single.points);
          final appearance = tester.element(find.byType(CityMapPage)).read<AppearanceCubit>();
          await appearance.setMapStyle(SteriaMapStyle.paper);
          await tester.pump();
          for (var i = 0; i < 10; i++) {
            await tester.pump(const Duration(milliseconds: 250));
          }
          expect(find.byType(vt.VectorTileLayer), findsOneWidget);
          expect(polygons().single.hitValue, 'samui-osm-way-1144600397');
          expect(polygons().single.points.length, greaterThan(originalRing.length));
          expect(polygons().single.borderColor, const Color(0xff7d6a52));
          expect(controller.camera.center, beforeStyleCenter);
          expect(controller.camera.zoom, beforeStyleZoom);
          expect(calls.where((r) => r.url.path == '/v1/map/features'), hasLength(beforeStyleReads));
          final oldLauncher=UrlLauncherPlatform.instance;
          final launcher=_MapCreditLauncher();
          UrlLauncherPlatform.instance=launcher;
          addTearDown(()=>UrlLauncherPlatform.instance=oldLauncher);
          await tester.tap(find.byKey(const ValueKey('map-credit-openfreemap')));
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('map-credit-openmaptiles')));
          await tester.pump();
          expect(launcher.urls,['https://openfreemap.org/','https://www.openmaptiles.org/']);
          final originalCorner = originalRing.first;
          final point = LatLng(originalCorner.latitude + .0000001, originalCorner.longitude + .0000001);
          // The new medium sheet is taller; prior selection may have
          // moved the camera. Put the original unrounded corner in an
          // exposed map strip rather than accidentally tapping the status UI.
          final rect=tester.getRect(map);
          final current=controller.camera.latLngToScreenOffset(point);
          final desired=Offset(rect.width*.72,rect.height*.37);
          controller.move(controller.camera.screenOffsetToLatLng(rect.size.center(Offset.zero)+current-desired),controller.camera.zoom);
          await tester.pump(const Duration(milliseconds:350));await tester.pumpAndSettle();
          final global = tester.getTopLeft(map) + controller.camera.latLngToScreenOffset(point);
          await tester.tapAt(global);
          await tester.pumpAndSettle();
          expect(find.text('Дом 1'), findsOneWidget);
          expect(find.text('Подробнее'), findsOneWidget);
          final selectedPosition = controller.camera.center;
          await appearance.setMapStyle(SteriaMapStyle.osm);
          await tester.pumpAndSettle();
          expect(find.text('Дом 1'), findsOneWidget);
          expect(polygons().single.points, originalRing);
          expect(controller.camera.center, selectedPosition);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          final beforeFailureCenter=controller.camera.center;
          await appearance.setMapStyle(SteriaMapStyle.plan);
          for(var i=0;i<5;i++)await tester.pump(const Duration(milliseconds:100));
          expect(find.text(mapStyleUnavailable),findsOneWidget);
          expect(find.byType(TileLayer),findsOneWidget);
          expect(appearance.state.mapStyle,SteriaMapStyle.plan);
          expect(polygons().single.points,originalRing);
          expect(controller.camera.center,beforeFailureCenter);
          await appearance.setMapStyle(SteriaMapStyle.osm);
          await tester.pumpAndSettle();
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
          expect(calls.where((r) => r.url.host == 'tiles.openfreemap.org'), isEmpty);
        }
        await apply('withInfo');
        await tester.tap(find.byKey(const ValueKey('city-selector')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Санкт-Петербург').last);
        await tester.pumpAndSettle();
        expect(tester.widget<CityMapPage>(find.byType(CityMapPage)).city.id, 'spb');
        expect(find.descendant(of: filter, matching: find.text('Все здания')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == '/v1/cities') return fixture.jsonResponse(fixture.catalog);
        if (r.url.path == '/v1/city/houses') return fixture.jsonResponse({'houses':[], 'total':0});
        if (r.url.path == '/v1/map/features') {
          if (pendingRefresh != null) return pendingRefresh!.future;
          return viewport(r.url.queryParameters['city']);
        }
        return http.Response('', 404);
      }));
    });
  }
}
