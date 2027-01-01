import 'dart:async';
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
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';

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

void main() {
  test('new canonical info flag is strictly typed; old flag never classifies', () {
    expect(CityFeature.fromJson(_feature(0, true)).hasMeaningfulInfo, isTrue);
    expect(CityFeature.fromJson(_feature(0, false)).hasMeaningfulInfo, isFalse);
    expect(CityFeature.fromJson(_feature(0, null)).hasMeaningfulInfo, isNull);
    expect(CityFeature.fromJson(_feature(0, 'true')).hasMeaningfulInfo, isNull);
  });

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
        await launch(tester, width: width, loadCities: true);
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
        List<Polygon<String>> polygons() => tester.widget<PolygonLayer<String>>(
          find.byType(PolygonLayer<String>)).polygons;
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
