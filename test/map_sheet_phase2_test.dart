import 'dart:async';
import 'dart:ui' show SemanticsAction, SemanticsFlag;
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'dart:convert';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/widgets/steria_sheet.dart';
import 'package:steriaf/ui/widgets/map_hit_target.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'launch.dart';
import 'metropolises_test.dart' as fixture;

const _a = 'msk-osm-way-770001';
const _b = 'msk-osm-way-770002';
const _c = 'msk-osm-way-770003';
const _d = 'msk-osm-way-770004';
const _e = 'msk-osm-way-770005';
final _center = LatLng(fixture.lat('msk'), fixture.lon('msk'));
final _upperA = LatLng(_center.latitude + .00022, _center.longitude - .00035);
final _upperB = LatLng(_center.latitude + .00020, _center.longitude + .00035);
final _lower = LatLng(_center.latitude - .00022, _center.longitude);
final _marker = LatLng(_center.latitude + .00023, _center.longitude);
Map<String,dynamic> _polygon(String id, String name, LatLng point, bool info, {String? address}) => {
  'type':'Feature','id':id,
  'properties':{'name':name,'address':address ?? 'Адрес $name','source':'OpenStreetMap','has_meaningful_info':info},
  'geometry':{'type':'Polygon','coordinates':[[
    [point.longitude-.00005,point.latitude-.000035], [point.longitude+.00005,point.latitude-.000035],
    [point.longitude+.00005,point.latitude+.000035], [point.longitude-.00005,point.latitude+.000035],
    [point.longitude-.00005,point.latitude-.000035],
  ]]},
};
Map<String,dynamic> _point(String id, String name, LatLng p, {String? address}) => {
  'type':'Feature','id':id,'properties':{'name':name,'address':address ?? 'Адрес $name','has_meaningful_info':false},
  'geometry':{'type':'Point','coordinates':[p.longitude,p.latitude]},
};
final _data = {'type':'FeatureCollection','features':[
  _polygon(_a,'Верхний А',_upperA,true), _polygon(_b,'Верхний Б',_upperB,false),
  _polygon(_c,'Нижний В',_lower,true), _point(_d,'Точка Г',_marker), _point(_e,'Точка Д',_marker),
]};

void main() {
  test('overlapping markers use nearest exact physical point, ties stay a choice', () {
    final points = {'a':const Offset(0,0),'b':const Offset(20,0),'c':const Offset(20,0)};
    expect(nearestMapTargets(const Offset(1,0),points.keys,(id)=>points[id]!), ['a']);
    expect(nearestMapTargets(const Offset(20,0),points.keys,(id)=>points[id]!), ['b','c']);
    expect(nearestMapTargets(const Offset(80,0),points.keys,(id)=>points[id]!), isEmpty);
  });
  test('occlusion correction is absent for visible targets and uses landscape side if necessary', () {
    const portrait = Size(390, 844);
    const panel = Rect.fromLTWH(0, 390, 390, 380);
    expect(mapPreviewVisibleTarget(viewport:portrait,sheet:panel,target:const Offset(190,300)),isNull);
    expect(mapPreviewVisibleTarget(viewport:portrait,sheet:panel,target:const Offset(190,460)),const Offset(190,270));
    const landscape=Size(844,390), half=Rect.fromLTWH(102,160,640,150), top=Rect.fromLTWH(0,0,520,130);
    final side=mapPreviewVisibleTarget(viewport:landscape,sheet:half,target:const Offset(700,220),topControls:top);
    expect(side,isNotNull); expect(side!.dx,greaterThan(half.right));
  });
  testWidgets('SPb preview never fetches details; stale explicit Details read cannot open replaced building', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final cities=await CityCubit.load(); addTearDown(cities.close);
    const a='spb-osm-way-701',b='spb-osm-way-702';
    final center=LatLng(City.spb.lat,City.spb.lon);
    final first=LatLng(center.latitude+.00023,center.longitude-.0004);
    final second=LatLng(center.latitude+.00023,center.longitude+.0004);
    final firstRead=Completer<http.Response>();
    final calls=<http.Request>[];
    final opened=<HouseData>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(BlocProvider.value(value:cities,child:MaterialApp(home:CityMapPage(city:City.spb,onOpen:opened.add))));
      final map=find.byType(FlutterMap);
      final controller=tester.widget<FlutterMap>(map).mapController!;
      controller.move(center,18); await tester.pump(const Duration(milliseconds:350)); await tester.pumpAndSettle();
      Future<void> select(LatLng point) async {await tester.tapAt(tester.getTopLeft(map)+controller.camera.latLngToScreenOffset(point));await tester.pumpAndSettle();}
      await select(first);
      expect(find.text('Первый контур'),findsOneWidget);
      expect(calls.where((r)=>r.url.path.startsWith('/v1/feature/')),isEmpty);
      await tester.tap(find.byKey(const ValueKey('map-preview-details'))); await tester.pump();
      expect(calls.where((r)=>r.url.path=='/v1/feature/$a'),hasLength(1));
      expect(find.text('Открываю…'),findsOneWidget);
      await select(second);
      expect(find.text('Второй адрес'),findsOneWidget);
      firstRead.complete(fixture.jsonResponse({'city':'spb','id':a,'status':'known','house':{'city_id':'spb','feature_id':a,'r_name':'Первый точный','r_adress':'Первый адрес'}}));
      await tester.pumpAndSettle(); expect(opened,isEmpty);
      await tester.tap(find.byKey(const ValueKey('map-preview-details'))); await tester.pumpAndSettle();
      expect(opened.single.name,'Уточнённый второй адрес');
      expect(opened.single.address,'Уточнённый второй адрес');
      expect(opened.single.featureId,b);
      expect(calls.where((r)=>r.url.path=='/v1/feature/$b'),hasLength(1));
      expect(calls.every((r)=>r.method=='GET'),isTrue);
      expect(tester.takeException(),isNull);
    },()=>MockClient((r)async{
      calls.add(r);
      if(r.url.path=='/v1/map/features') return fixture.jsonResponse({'features':[_point(a,'Первый контур',first),_point(b,'',second,address:'Второй адрес')]});
      if(r.url.path=='/v1/feature/$a') return firstRead.future;
      if(r.url.path=='/v1/feature/$b') return fixture.jsonResponse({'city':'spb','id':b,'status':'known','house':{'city_id':'spb','feature_id':b,'r_name':'','r_adress':'Уточнённый второй адрес'}});
      return http.Response('',404);
    }));
  });
  for (final (design,dark,reduced,width) in [('glass',false,false,390.0),('glass',true,true,320.0),('classic',false,false,390.0),('classic',true,true,320.0)]) {
    testWidgets('$design dark=$dark reduced=$reduced exact local map preview and one settled camera read', (tester) async {
      SharedPreferences.setMockInitialValues({'appearance.design':design,'appearance.themeMode':dark?'dark':'light',
        'appearance.animations':!reduced,'location.city':'msk','location.cities':json.encode(fixture.catalog())});
      if (width==320) {
        tester.platformDispatcher.textScaleFactorTestValue=1.35;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      final requests=<http.Request>[];
      var supplied = _data;
      await http.runWithClient(() async {
        await launch(tester,width:width,loadCities:true);
        final bar = design=='glass' ? find.byType(GlassTabBar):find.byType(BottomNavigationBar);
        await tester.tap(find.descendant(of:bar,matching:find.text('Карта'))); await tester.pumpAndSettle();
        final map=find.byType(FlutterMap);
        final controller=tester.widget<FlutterMap>(map).mapController!;
        List<Polygon<String>> polygons()=>tester.widget<PolygonLayer<String>>(find.byType(PolygonLayer<String>)).polygons;
        Polygon<String> poly(String id)=>polygons().singleWhere((p)=>p.hitValue==id);
        int reads()=>requests.where((r)=>r.url.path=='/v1/map/features').length;
        Future<void> settle() async { await tester.pumpAndSettle(); await tester.pump(const Duration(milliseconds:350)); await tester.pumpAndSettle(); }
        Future<void> tapPoint(LatLng p) async {
          final tap = tester.getTopLeft(map)+controller.camera.latLngToScreenOffset(p);
          await tester.tapAt(tap); await tester.pump();
        }
        controller.move(_center,17.5); await settle();
        // Freeze exact synthetic geometry in the actual visible strip between
        // controls and the upcoming half panel. This exercises real screen
        // hit points at each viewport rather than assuming a geographic offset
        // corresponds to the same pixels in Classic/Glass or enlarged text.
        final mapRect = tester.getRect(map);
        final hostGeometry = tester.widget<SteriaSheetHost>(find.byType(SteriaSheetHost));
        final sheetTop = mapRect.height - hostGeometry.bottomInset - hostGeometry.maxHeight*.5;
        final topControls = tester.getRect(find.byKey(const ValueKey('map-status-pane'))).bottom - mapRect.top;
        expect(topControls + 14, lessThan(sheetTop - 24), reason:'An actual selectable map strip remains visible');
        final visibleY = (sheetTop - 38).clamp(topControls + 14, sheetTop - 24).toDouble();
        final futureCamera = controller.camera.withPosition(center:_center,zoom:18);
        final upperA = futureCamera.screenOffsetToLatLng(Offset(mapRect.width*.25,visibleY));
        final upperB = futureCamera.screenOffsetToLatLng(Offset(mapRect.width*.70,visibleY));
        final markerPoint = futureCamera.screenOffsetToLatLng(Offset(mapRect.width*.5,visibleY));
        final lower = futureCamera.screenOffsetToLatLng(Offset(mapRect.width*.5,sheetTop+60));
        supplied = {'type':'FeatureCollection','features':[
          _polygon(_a,'Верхний А',upperA,true),_polygon(_b,'  ',upperB,false,address:'Верхний Б, 12'),
          _polygon(_c,'Нижний В',lower,true),_point(_d,'',markerPoint,address:'Точка Г, 9'),_point(_e,'Точка Д',markerPoint),
        ]};
        controller.move(_center,18); await settle();
        final initialReads=reads();
        expect(tester.widget<ExcludeSemantics>(find.byKey(const ValueKey('map-coordinate-canvas'))).excluding, isTrue);
        expect(find.semantics.byPredicate((node) =>
          node.label.isEmpty && node.getSemanticsData().hasAction(SemanticsAction.tap) &&
          node.rect.width >= mapRect.width*.95 && node.rect.height >= mapRect.height*.95
        ).evaluate(), isEmpty, reason:'No anonymous action covers the coordinate canvas');
        // Polygon paint is not a second gesture owner. An absent layer-hit
        // result must not consume the canonical map pointer tap.
        expect(tester.widget<PolygonLayer<String>>(find.byType(PolygonLayer<String>)).hitNotifier, isNull);
        final contourTap = tester.widget<GestureDetector>(find.byKey(const ValueKey('map-contour-tap')));
        expect(contourTap.excludeFromSemantics, isTrue);
        expect(contourTap.onTapUp, isNotNull);
        final empty = tester.getTopLeft(map)+Offset(mapRect.width*.25+25,visibleY);
        await tester.tapAt(empty); await settle();
        expect(find.byKey(const ValueKey('map-preview-details')),findsNothing);
        expect(reads(),initialReads);
        final canceled = await tester.startGesture(tester.getTopLeft(map)+controller.camera.latLngToScreenOffset(upperA));
        await canceled.cancel(); await settle();
        expect(find.byKey(const ValueKey('map-preview-details')),findsNothing);
        final multiA = await tester.startGesture(tester.getTopLeft(map)+controller.camera.latLngToScreenOffset(upperA));
        final multiB = await tester.startGesture(tester.getTopLeft(map)+controller.camera.latLngToScreenOffset(upperB));
        await multiB.cancel(); await multiA.up(); await settle();
        expect(find.byKey(const ValueKey('map-preview-details')),findsNothing);
        expect(reads(),initialReads);
        final oldA=poly(_a); final oldB=poly(_b);
        expect(tester.getSize(find.byKey(const ValueKey('feature-$_d'))).height,greaterThanOrEqualTo(44));
        expect(tester.widget<IconButton>(find.byKey(const ValueKey('feature-$_d'))).tooltip, startsWith('Точка Г, 9 ·'));
        expect(tester.getSize(find.byKey(const ValueKey('map-credit-osm'))).height,greaterThanOrEqualTo(44));
        final host=find.byType(SteriaSheetHost);
        final header=find.byKey(const ValueKey('steria-sheet-detent'));
        Future<void> close() => tester.sendKeyEvent(LogicalKeyboardKey.escape);
        final sheet=tester.widget<SteriaSheetHost>(host).controller;
        await tapPoint(upperA);
        expect(poly(_a).borderColor,oldA.borderColor);
        expect(poly(_a).borderStrokeWidth,greaterThan(oldA.borderStrokeWidth));
        expect(poly(_a).color!.a,greaterThan(oldA.color!.a));
        expect(poly(_b).borderStrokeWidth,oldB.borderStrokeWidth);
        await settle();
        expect(find.text('Верхний А'),findsOneWidget);
        expect(find.byKey(const ValueKey('map-preview-details')),findsOneWidget);
        expect(sheet.detent,SteriaSheetDetent.half);
        expect(sheet.heightFraction,closeTo(.5,.03));
        final credit = find.byKey(const ValueKey('map-credit-osm'));
        expect(credit.hitTestable(), findsOneWidget);
        expect(tester.getRect(credit).bottom, lessThan(tester.getRect(bar).top));
        expect(find.byKey(const ValueKey('map-zoom-in')).hitTestable(), findsOneWidget);
        expect(reads(),initialReads,reason:'Visible selected building needs no camera move/read');
        await tapPoint(upperB); await settle();
        expect(find.text('Верхний Б, 12'),findsOneWidget);
        expect(find.text('Верхний А'),findsNothing);
        expect(tester.widget<SteriaSheetHost>(host).controller,same(sheet));
        expect(poly(_a).borderStrokeWidth,oldA.borderStrokeWidth);
        expect(poly(_b).borderColor,oldB.borderColor);
        expect(poly(_b).borderStrokeWidth,greaterThan(oldB.borderStrokeWidth));
        await tester.tap(header); await tester.pumpAndSettle();
        expect(sheet.detent,SteriaSheetDetent.full);
        expect(sheet.heightFraction,closeTo(1,.03));
        await tester.tap(header); await tester.pumpAndSettle();
        expect(sheet.detent,SteriaSheetDetent.half);
        final gesture=await tester.startGesture(tester.getCenter(header));
        await gesture.moveBy(const Offset(0,35)); await tester.pump();
        await gesture.cancel(); await tester.pumpAndSettle();
        expect(sheet.detent,SteriaSheetDetent.half);
        await close(); await settle();
        expect(sheet.detent,SteriaSheetDetent.closed);
        expect(poly(_b).borderStrokeWidth,oldB.borderStrokeWidth);
        expect(reads(),initialReads);
        // There is no cross (AGENTS.md): an empty place on the map closes it.
        expect(find.byIcon(Icons.close),findsNothing);
        expect(find.byIcon(CupertinoIcons.xmark),findsNothing);
        await tapPoint(upperB); await settle();
        expect(sheet.detent,SteriaSheetDetent.half);
        await tester.tapAt(empty); await settle();
        expect(sheet.detent,SteriaSheetDetent.closed);
        expect(reads(),initialReads);
        // A co-located pair cannot be silently resolved by layer paint order.
        await tapPoint(markerPoint); await settle();
        expect(find.text('Несколько объектов в этой точке'),findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('map-choose-$_d'))); await settle();
        expect(find.text('Точка Г, 9'),findsOneWidget);
        await close(); await settle();
        final beforeLower=reads(); final oldCenter=controller.camera.center;
        await tapPoint(lower); // selected building is under the new half sheet
        expect(poly(_c).borderStrokeWidth,greaterThan(oldA.borderStrokeWidth));
        if(!reduced){ await tester.pump(const Duration(milliseconds:100)); expect(reads(),beforeLower); }
        await settle();
        expect(find.text('Нижний В'),findsOneWidget);
        expect(controller.camera.center,isNot(oldCenter));
        expect(reads(),beforeLower+1);
        // After automatic camera correction, close and physically hit the
        // same now-visible polygon, not its old screen position or list row.
        await close(); await settle();
        expect(sheet.detent,SteriaSheetDetent.closed);
        expect(poly(_c).borderStrokeWidth,oldA.borderStrokeWidth);
        final afterClose=reads(); final correctedCenter=controller.camera.center;
        await tapPoint(lower); await settle();
        expect(find.text('Нижний В'),findsOneWidget);
        expect(sheet.detent,SteriaSheetDetent.half);
        expect(poly(_c).borderStrokeWidth,greaterThan(oldA.borderStrokeWidth));
        expect(controller.camera.center, correctedCenter);
        expect(reads(),afterClose);
        // The named list is the accessibility-equivalent exact selection
        // route for both polygon and point-marker objects. Invoke its actual
        // semantic actions, not a synthetic coordinate at a node's centre.
        await close(); await settle();
        Future<void> pressNamed(String label, LogicalKeyboardKey key) async {
          final target = find.semantics.byLabel(label);
          expect(target.evaluate(),hasLength(1));
          expect(target.evaluate().single.getSemanticsData().hasFlag(SemanticsFlag.isFocusable),isTrue,
            reason:'Named target must expose focusability: $label');
          bool focused() => target.evaluate().single.getSemanticsData().hasFlag(SemanticsFlag.isFocused);
          for (var step=0;step<40 && !focused();step++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pumpAndSettle();
          }
          expect(focused(),isTrue, reason:'Tab traversal reaches $label');
          await tester.sendKeyEvent(key);
          await settle();
        }
        const listLabel='Объекты в этой области';
        const rowLabel='Нижний В · Адрес Нижний В · Есть сведения';
        for (var i=0;i<3;i++) {
          if(i==0) {
            tester.semantics.tap(find.semantics.byLabel(listLabel));
            await tester.pumpAndSettle();
          } else {
            await pressNamed(listLabel, i==1 ? LogicalKeyboardKey.enter : LogicalKeyboardKey.space);
          }
          expect(find.text('Объекты в этой области'),findsWidgets);
          final row = find.semantics.byLabel(rowLabel);
          expect(row.evaluate(),hasLength(1));
          expect(row.evaluate().single.getSemanticsData().hasAction(SemanticsAction.tap),isTrue);
          if(i==0) { tester.semantics.tap(row); await settle(); }
          else { await pressNamed(rowLabel, i==1 ? LogicalKeyboardKey.enter : LogicalKeyboardKey.space); }
          expect(find.text('Нижний В'),findsOneWidget);
          expect(sheet.detent,SteriaSheetDetent.half);
          expect(reads(),afterClose);
          if(i<2) {
            if(i==0) { tester.semantics.tap(find.semantics.byLabel('Закрыть')); } else { await close(); }
            await settle();
            expect(sheet.detent,SteriaSheetDetent.closed);
          }
        }
        // Real map can be dragged while the nonmodal panel stays selected.
        final beforeDrag = reads();
        final gestureMap=await tester.startGesture(tester.getTopLeft(map)+Offset(width*.4,250));
        await gestureMap.moveBy(const Offset(65,0)); await tester.pump();
        await gestureMap.up(); await settle();
        expect(find.text('Нижний В'),findsOneWidget);
        expect(sheet.detent,SteriaSheetDetent.half);
        expect(reads(), inInclusiveRange(beforeDrag, beforeDrag+1));
        await close(); await settle();
        final beforeZoom=reads(); final zoom=controller.camera.zoom;
        await tester.tap(find.byKey(const ValueKey('map-zoom-in')));
        if (!reduced) await tester.pump(const Duration(milliseconds:50));
        await tester.tap(find.byKey(const ValueKey('map-zoom-out')));
        if (!reduced) await tester.pump(const Duration(milliseconds:50));
        await tester.tap(find.byKey(const ValueKey('map-zoom-out')));
        if(!reduced) expect(reads(),beforeZoom);
        await settle();
        expect(controller.camera.zoom,closeTo(zoom-1,.01));
        expect(reads(),beforeZoom+1);
        if (!reduced) {
          final beforeCatch = reads();
          final startZoom = controller.camera.zoom;
          await tester.tap(find.byKey(const ValueKey('map-zoom-in')));
          await tester.pump(); await tester.pump(const Duration(milliseconds:80));
          final caught = controller.camera.zoom;
          expect(caught, inExclusiveRange(startZoom, startZoom+1));
          final hold = await tester.startGesture(tester.getCenter(map));
          await tester.pump(const Duration(milliseconds:200));
          expect(controller.camera.zoom,closeTo(caught,.001));
          expect(reads(),beforeCatch);
          await hold.cancel(); await settle();
          expect(reads(),inInclusiveRange(beforeCatch,beforeCatch+1));
        }
        if (design == 'glass' && !dark) {
          controller.move(_center,18); await settle();
          await tapPoint(lower); await settle();
          tester.view.physicalSize = const Size(844,390);
          await settle();
          expect(find.text('Нижний В'),findsOneWidget);
          expect(sheet.detent,SteriaSheetDetent.half);
          expect(header.hitTestable(),findsOneWidget);
          await close(); await settle();
        }
        expect(requests.where((r)=>r.url.path.startsWith('/v1/feature/')),isEmpty);
        expect(requests.where((r)=>r.method!='GET'),isEmpty);
        expect(tester.takeException(),isNull);
      },()=>MockClient((r)async {
        requests.add(r);
        if(r.url.path=='/v1/map/features') return fixture.jsonResponse(supplied);
        return fixture.response(r);
      }));
    });
  }
}
