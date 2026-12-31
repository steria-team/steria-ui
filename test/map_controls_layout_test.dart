import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';

import 'launch.dart';
import 'metropolises_test.dart' as fixture;

Map<String, dynamic> _viewport() {
  final original = (fixture.polygon('msk')['features'] as List).single as Map;
  return {
    'features': [
      for (final (i, info) in [true, false, null].indexed)
        {...original, 'id': 'msk-osm-way-${42+i}', 'properties': {
          ...original['properties'] as Map,
          if (info != null) 'has_meaningful_info': info,
        }},
    ],
    'truncated': true,
  };
}

void main() {
  for (final (design, width, height, dark) in [
    ('glass',1363.0,936.0,false), ('classic',1363.0,936.0,true),
    ('glass',844.0,390.0,true), ('classic',844.0,390.0,false),
    ('glass',320.0,844.0,true), ('glass',390.0,844.0,false),
    ('classic',320.0,844.0,false), ('classic',390.0,844.0,true),
  ]) {
    testWidgets('map controls footprint $design ${width.toInt()}x${height.toInt()}', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design, 'appearance.animations': false,
        'appearance.themeMode': dark ? 'dark' : 'light',
        'location.cities': json.encode(fixture.catalog()), 'location.city':'msk',
      });
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        await launch(tester, width: width, loadCities:true);
        tester.view.physicalSize=Size(width,height);
        await tester.pumpAndSettle();
        final bar = design == 'glass' ? find.byType(GlassTabBar) : find.byType(BottomNavigationBar);
        final mapTab = find.descendant(of:bar, matching:find.text('Карта'));
        final searchTab = find.descendant(of:bar, matching:find.text('Поиск'));
        await tester.tap(mapTab);
        await tester.pumpAndSettle();
        final map = find.byType(FlutterMap);
        final controller = tester.widget<FlutterMap>(map).mapController!;
        controller.move(const LatLng(55.75,37.62),18);
        await tester.pump(const Duration(milliseconds:350));
        await tester.pumpAndSettle();
        final filter = find.byKey(const ValueKey('map-information-filter'));
        final city = find.byKey(const ValueKey('city-selector'));
        final list = find.byKey(const ValueKey('map-loaded-objects'));
        final zoom = find.byKey(const ValueKey('map-zoom-in'));
        Widget? pane;
        tester.element(filter).visitAncestorElements((element) {
          if(element.widget is GlassSurface || element.widget is Card) {
            pane=element.widget; return false;
          }
          return true;
        });
        expect(pane, isNotNull);
        final rect=tester.getRect(find.byWidget(pane!));
        final viewport=tester.getRect(map);
        final area=rect.width*rect.height;
        final share=100*area/(viewport.width*viewport.height);
        debugPrintSynchronously('MAP_FOOTPRINT $design ${width.toInt()}x${height.toInt()} pane=${rect.width.toStringAsFixed(1)}x${rect.height.toStringAsFixed(1)} area=${area.toStringAsFixed(0)} share=${share.toStringAsFixed(2)}%');
        expect(filter.hitTestable(), findsOneWidget);
        expect(city.hitTestable(), findsOneWidget);
        expect(list.hitTestable(), findsOneWidget);
        expect(searchTab.hitTestable(), findsOneWidget);
        expect(zoom.hitTestable(), findsOneWidget);
        expect(tester.getSize(filter).height, greaterThanOrEqualTo(48));
        expect(rect.top, greaterThanOrEqualTo(tester.getRect(city).bottom));
        expect(find.text('Со сведениями'), findsOneWidget);
        expect(find.text('Без сведений'), findsOneWidget);
        expect(find.text('Неизвестно'), findsOneWidget);
        final before=requests.where((r)=>r.url.path=='/v1/map/features').length;
        await tester.tap(filter);
        await tester.pumpAndSettle();
        final option=find.byKey(const ValueKey('map-information-filter-withInfo'));
        expect(option.hitTestable(), findsOneWidget);
        await tester.tap(option);
        await tester.pumpAndSettle();
        expect(tester.widget<PolygonLayer<String>>(find.byType(PolygonLayer<String>)).polygons, hasLength(1));
        expect(requests.where((r)=>r.url.path=='/v1/map/features'),hasLength(before));
        expect(requests.where((r)=>r.method!='GET'),isEmpty);
        expect(tester.takeException(),isNull);
      }, ()=>MockClient((r) async {
        requests.add(r);
        if(r.url.path=='/v1/map/features') return fixture.jsonResponse(_viewport());
        return fixture.response(r);
      }));
    });
  }
}
