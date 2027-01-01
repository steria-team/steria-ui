import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show SemanticsAction, SemanticsFlag;
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'dart:convert';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:steriaf/ui/widgets/map_contour_layer.dart';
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
import 'package:steriaf/ui/widgets/city_sheet_shell.dart';
import 'package:steriaf/ui/widgets/map_building_sheet.dart';
import 'package:steriaf/ui/widgets/building_card_loader.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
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

// Freeze physical points only in real uncovered map space, not behind the
// attribution/coverage/zoom controls that rise with the medium sheet.
const _floatingKeys=['map-zoom-in','map-zoom-out','map-city-coverage',
  'map-credits','map-credit-dataset','map-credit-nyc','map-credit-openfreemap','map-credit-openmaptiles'];
List<Rect> _mapControlRects(WidgetTester tester,Rect map,{bool live=false}) => [
  for(final key in ['map-status-pane','city-selector',..._floatingKeys])
    if((live&&_floatingKeys.contains(key)?find.byKey(ValueKey(key)).hitTestable():find.byKey(ValueKey(key))).evaluate().isNotEmpty)
      tester.getRect(find.byKey(ValueKey(key))).shift(-map.topLeft),
];
({Offset a,Offset b,Offset marker,Offset empty}) _safeFixturePoints(
  WidgetTester tester,Rect map,double sheetTop,double shift,{bool bothMarkers=false,bool horizontalZoom=false}) {
  Rect? rect(String key){final f=find.byKey(ValueKey(key));return f.evaluate().isEmpty?null:tester.getRect(f).shift(-map.topLeft);}
  final zoomIn=rect('map-zoom-in'),zoomOut=rect('map-zoom-out');
  final occupied=[..._mapControlRects(tester,map),
    for(final key in _floatingKeys)
      if(!(horizontalZoom&&key.startsWith('map-zoom')))
        if(rect(key) case final r?)r.translate(0,-shift-(horizontalZoom&&key=='map-city-coverage'?40:0)),
    if(horizontalZoom&&zoomIn!=null&&zoomOut!=null)
      Rect.fromLTWH(zoomOut.right-zoomIn.width-zoomOut.width-4,
        zoomOut.top-shift,zoomIn.width+zoomOut.width+4,math.max(zoomOut.height,zoomIn.height)),
    // The narrower coverage label may wrap by another line when the two
    // 44px horizontal zoom targets claim a larger right inset.
    if(horizontalZoom)if(rect('map-city-coverage') case final r?)
      Rect.fromLTRB(r.left,r.top-shift-68,math.min(r.right,map.width-116),r.bottom-shift-40),
  ];
  bool free(Offset p,double radius)=>p.dx>=radius+8&&p.dx<=map.width-radius-8&&
    p.dy>=radius+8&&p.dy<=sheetTop-radius-8&&
    occupied.every((r)=>!r.inflate(radius+2).contains(p));
  final grid=[for(double y=28;y<sheetTop-8;y+=6)for(double x=20;x<map.width-12;x+=6)Offset(x,y)];
  Offset choose(double radius,Offset ideal,List<Offset> others,{double separation=52}){
    final candidates=grid.where((p)=>free(p,radius)&&others.every((o)=>(o-p).distance>=separation)).toList()
      ..sort((a,b)=>(a-ideal).distanceSquared.compareTo((b-ideal).distanceSquared));
    expect(candidates,isNotEmpty,reason:'Real unobstructed space at sheetTop=$sheetTop radius=$radius, controls=$occupied other targets=$others');
    return candidates.first;
  }
  final marker=choose(22,Offset(map.width*.44,sheetTop-100),[]);
  final a=choose(bothMarkers?22:10,Offset(map.width*.20,sheetTop-55),[marker]);
  final b=choose(bothMarkers?22:10,Offset(map.width*.60,sheetTop-100),[marker,a]);
  final empty=choose(4,a+const Offset(32,0),[marker,a,b],separation:32);
  return(a:a,b:b,marker:marker,empty:empty);
}
void _expectUnobstructed(WidgetTester tester,Rect map,Offset global,{double radius=0}) {
  final local=global-map.topLeft;
  // Controls that step aside for the card take no taps.
  for(final r in _mapControlRects(tester,map,live:true)){
    expect(r.inflate(radius).contains(local),isFalse,reason:'Exact physical hit $global intersects map control ${r.shift(map.topLeft)}');
  }
}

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
  testWidgets('SPb root sheet debounces exact partial reads, ignores stale response and reuses full detail', (tester) async {
    SharedPreferences.setMockInitialValues({
      'appearance.design':'glass','appearance.animations':false,
      'location.city':'spb','location.cities':json.encode(fixture.catalog()),
    });
    const a='spb-osm-way-701',b='spb-osm-way-702';
    final center=LatLng(City.spb.lat,City.spb.lon);
    var first=LatLng(center.latitude+.00023,center.longitude-.0004);
    var second=LatLng(center.latitude+.00023,center.longitude+.0004);
    final firstRead=Completer<http.Response>();
    final calls=<http.Request>[];
    Iterable<http.Request> featureCalls(String id)=>calls.where((r)=>r.url.path=='/v1/feature/$id');
    await http.runWithClient(() async {
      await launch(tester,width:390,loadCities:true);
      await tester.tap(find.text('Карта').last); await tester.pumpAndSettle();
      final rootMap=find.byType(CityMapPage);
      final map=find.descendant(of:rootMap,matching:find.byType(FlutterMap));
      final controller=tester.widget<FlutterMap>(map).mapController!;
      controller.move(center,17.5); await tester.pump(const Duration(milliseconds:350)); await tester.pumpAndSettle();
      final root=find.byType(CitySheetShell);
      final rootRect=tester.getRect(root),mapRect=tester.getRect(map);
      final context=tester.element(root),safe=MediaQuery.paddingOf(context);
      final geometry=mapBuildingSheetLayout(context,available:rootRect.height-safe.top,compactBottom:tester.widget<CitySheetShell>(root).tabBottom+8,partialBottom:safe.bottom+8,ambiguous:false);
      final sheetTop=rootRect.bottom-geometry.mediumEdge-mapRect.top;
      final shift=math.max(0.0,geometry.mediumEdge-(tester.widget<CitySheetShell>(root).tabBottom+8));
      final points=_safeFixturePoints(tester,mapRect,sheetTop,shift,bothMarkers:true);
      final camera=controller.camera.withPosition(center:center,zoom:18);
      first=camera.screenOffsetToLatLng(points.a);
      second=camera.screenOffsetToLatLng(points.b);
      controller.move(center,18); await tester.pump(const Duration(milliseconds:350)); await tester.pumpAndSettle();
      final session=CitySheetScope.maybeOf(tester.element(map))!.coordinator.building!;
      Future<void> select(String id) async {
        final target=find.byKey(ValueKey('feature-$id'));
        expect(target.hitTestable(),findsOneWidget,reason:'Actual visible exact marker $id');
        _expectUnobstructed(tester,tester.getRect(map),tester.getCenter(target));
        await tester.tap(target);
        await tester.pump();
        await tester.pump(); // root overlay registers and lays out without advancing the debounce clock
      }
      await select(a);
      expect(session.active,isTrue);
      expect(find.byKey(const ValueKey('map-building-title')),findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('map-building-title'))).data,'Первый контур');
      await tester.pump(const Duration(milliseconds:149));
      expect(featureCalls(a),isEmpty,reason:'No request before 150ms debounce');
      await tester.pump(const Duration(milliseconds:1)); await tester.pump();
      expect(featureCalls(a),hasLength(1));

      // A delayed A answer may not overwrite B. Repeated taps of the same
      // physical point must not restart or duplicate its exact read.
      for(var i=0;i<10;i++){await select(b);}
      expect(tester.widget<Text>(find.byKey(const ValueKey('map-building-title'))).data,'Второй адрес');
      expect(session.sheet.detent,SteriaSheetDetent.medium);
      expect(featureCalls(b),isEmpty);
      firstRead.complete(fixture.jsonResponse({'city':'spb','id':a,'status':'known','house':{'city_id':'spb','feature_id':a,'r_name':'Первый точный','r_adress':'Первый адрес'}}));
      await tester.pump();
      expect(find.text('Первый точный'),findsNothing);
      await tester.pump(const Duration(milliseconds:150)); await tester.pumpAndSettle();
      expect(featureCalls(a),hasLength(1)); expect(featureCalls(b),hasLength(1));
      expect(tester.widget<Text>(find.byKey(const ValueKey('map-building-title'))).data,'Уточнённый второй адрес');
      expect(find.text('Первый точный'),findsNothing);
      expect(find.byType(BuildingCardLoader),findsNothing);
      expect(find.byType(HousePicture),findsNothing);
      expect(calls.where((r)=>r.method!='GET'||r.url.path.startsWith('/v1/illustration/')||
        r.url.path.startsWith('/v1/photo/')||r.url.path=='/v1/house/nearby'),isEmpty);
      await tester.tap(find.byKey(const ValueKey('map-preview-details'))); await tester.pumpAndSettle();
      expect(session.current!.settled.value,isTrue);
      expect(find.byType(BuildingCardLoader),findsOneWidget);
      expect(find.byType(HousePicture),findsOneWidget);
      expect(rootMap,findsOneWidget);
      expect(tester.widget<FlutterMap>(map).mapController,same(controller));
      expect(featureCalls(b),hasLength(1),reason:'Full card reuses the partial canonical response');
      expect(find.text('Уточнённый второй адрес'),findsWidgets);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape); await tester.pumpAndSettle();
      expect(session.active,isTrue);expect(session.sheet.detent,SteriaSheetDetent.medium);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape); await tester.pumpAndSettle();
      expect(session.active,isFalse);
      expect(rootMap,findsOneWidget);
      expect(calls.where((r)=>r.method!='GET'),isEmpty);
      expect(tester.takeException(),isNull);
    },()=>MockClient((r)async{
      calls.add(r);
      if(r.url.path=='/v1/map/features') return fixture.jsonResponse({'features':[_point(a,'Первый контур',first),_point(b,'',second,address:'Второй адрес')]});
      if(r.url.path=='/v1/feature/$a') return firstRead.future;
      if(r.url.path=='/v1/feature/$b') return fixture.jsonResponse({'city':'spb','id':b,'status':'known','house':{'city_id':'spb','feature_id':b,'r_name':'','r_adress':'Уточнённый второй адрес'}});
      return fixture.response(r);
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
        final map=find.descendant(of:find.byType(CityMapPage),matching:find.byType(FlutterMap));
        final controller=tester.widget<FlutterMap>(map).mapController!;
        List<Polygon<String>> polygons()=>tester.widget<MapContourLayer>(find.byType(MapContourLayer)).polygons;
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
        // Closed root shell does not mount a building host. Compute the
        // target medium top from the same public responsive layout contract.
        final root=find.byType(CitySheetShell);
        final rootRect=tester.getRect(root);
        final context=tester.element(root);
        final safe=MediaQuery.paddingOf(context);
        final geometry=mapBuildingSheetLayout(context,
          available:rootRect.height-safe.top,
          compactBottom:tester.widget<CitySheetShell>(root).tabBottom+8,
          partialBottom:safe.bottom+8,ambiguous:false);
        final sheetTop=rootRect.bottom-geometry.mediumEdge-mapRect.top;
        final session=CitySheetScope.maybeOf(tester.element(map))!.coordinator.building!;
        final sheet=session.sheet;
        expect(find.byType(MapBuildingSheetHost),findsNothing);
        int detailReads(String id)=>requests.where((r)=>r.url.path=='/v1/feature/$id').length;
        void expectPartialTitle(String title){
          expect(tester.widget<Text>(find.byKey(ValueKey(sheet.detent==SteriaSheetDetent.compact?'map-building-short-title':'map-building-title'))).data,title);
          expect(session.current!.settled.value,isFalse);
          expect(find.byType(BuildingCardLoader),findsNothing);
          expect(find.byType(HousePicture),findsNothing);
        }
        void expectNoPartialMedia(){
          expect(requests.where((r)=>r.method!='GET'||r.url.path.startsWith('/v1/illustration/')||
            r.url.path.startsWith('/v1/photo/')||r.url.path=='/v1/house/nearby'),isEmpty);
        }
        final reserved=design=='classic'?rootRect.bottom-mapRect.bottom:tester.widget<CitySheetShell>(root).tabBottom+8;
        final shift=math.max(0.0,geometry.mediumEdge-reserved);
        final points=_safeFixturePoints(tester,mapRect,sheetTop,shift,horizontalZoom:width<360);
        final futureCamera = controller.camera.withPosition(center:_center,zoom:18);
        final upperA = futureCamera.screenOffsetToLatLng(points.a);
        final upperB = futureCamera.screenOffsetToLatLng(points.b);
        final markerPoint = futureCamera.screenOffsetToLatLng(points.marker);
        final lower = futureCamera.screenOffsetToLatLng(Offset(mapRect.width*.5,sheetTop+60));
        supplied = {'type':'FeatureCollection','features':[
          _polygon(_a,'Верхний А',upperA,true),_polygon(_b,'  ',upperB,false,address:'Верхний Б, 12'),
          _polygon(_c,'Нижний В',lower,true),_point(_d,'',markerPoint,address:'Точка Г, 9'),_point(_e,'Точка Д',markerPoint),
        ]};
        // The squares around the screen are kept, so new data needs a fact change.
        tester.element(map).read<CityCubit>().notifyCommittedBuildingFacts('msk',_a,'test-geometry-$design-$dark');
        controller.move(_center,18); await settle(); await settle();
        final initialReads=reads();
        expect(tester.widget<ExcludeSemantics>(find.byKey(const ValueKey('map-coordinate-canvas'))).excluding, isTrue);
        expect(find.semantics.byPredicate((node) =>
          node.label.isEmpty && node.getSemanticsData().hasAction(SemanticsAction.tap) &&
          node.rect.width >= mapRect.width*.95 && node.rect.height >= mapRect.height*.95
        ).evaluate(), isEmpty, reason:'No anonymous action covers the coordinate canvas');
        // Polygon paint is not a second gesture owner. An absent layer-hit
        // result must not consume the canonical map pointer tap.
        final contourTap = tester.widget<GestureDetector>(find.byKey(const ValueKey('map-contour-tap')));
        expect(contourTap.excludeFromSemantics, isTrue);
        expect(contourTap.onTapUp, isNotNull);
        final empty = tester.getTopLeft(map)+points.empty;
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
        expect(tester.getSize(find.byKey(const ValueKey('map-credits'))).height,greaterThanOrEqualTo(44));
        final host=find.byType(SteriaSheetHost);
        bool tabBarVisible()=>find.descendant(of:bar,matching:find.text('Поиск')).hitTestable().evaluate().isNotEmpty;
        final header=find.byKey(const ValueKey('steria-sheet-detent'));
        Future<void> close() => tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tapPoint(upperA);
        expect(detailReads(_a),0);
        expect(poly(_a).borderColor,oldA.borderColor);
        expect(poly(_a).borderStrokeWidth,greaterThan(oldA.borderStrokeWidth));
        expect(poly(_a).color!.a,greaterThan(oldA.color!.a));
        expect(poly(_b).borderStrokeWidth,oldB.borderStrokeWidth);
        await settle();
        expectPartialTitle('Верхний А');
        expect(detailReads(_a),1);
        expect(find.byKey(const ValueKey('map-preview-details')),findsOneWidget);
        expect(sheet.detent,SteriaSheetDetent.half);
        expect(sheet.heightFraction,closeTo(geometry.fraction(SteriaSheetDetent.medium),.03));
        final credit = find.byKey(const ValueKey('map-credits'));
        expect(credit.hitTestable(), findsOneWidget);
        expect(tester.getRect(credit).bottom, lessThanOrEqualTo(rootRect.bottom-geometry.mediumEdge+1));
        expect(tabBarVisible(),isFalse);
        // Over the card there is only the short credit, as in the mock-up.
        expect(find.byKey(const ValueKey('map-zoom-in')).hitTestable(), findsNothing);
        expect(reads(),initialReads,reason:'Visible selected building needs no camera move/read');
        _expectUnobstructed(tester,tester.getRect(map),tester.getTopLeft(map)+controller.camera.latLngToScreenOffset(upperB));
        await tapPoint(upperB); await settle();
        expectPartialTitle('Верхний Б, 12');
        expect(detailReads(_b),1);
        expectNoPartialMedia();
        expect(find.text('Верхний А'),findsNothing);
        expect(tester.widget<SteriaSheetHost>(host).controller,same(sheet));
        expect(poly(_a).borderStrokeWidth,oldA.borderStrokeWidth);
        expect(poly(_b).borderColor,oldB.borderColor);
        expect(poly(_b).borderStrokeWidth,greaterThan(oldB.borderStrokeWidth));
        final beforeFullCenter=controller.camera.center;
        final beforeFullReads=reads();
        await tester.tap(header); await tester.pumpAndSettle();
        expect(sheet.detent,SteriaSheetDetent.full);
        expect(sheet.heightFraction,closeTo(1,.03));
        expect(session.current!.settled.value,isTrue);
        expect(find.byType(BuildingCardLoader),findsOneWidget);
        expect(find.byType(HousePicture),findsOneWidget);
        expect(find.byType(CityMapPage),findsOneWidget);
        expect(tester.widget<FlutterMap>(map).mapController,same(controller));
        expect(detailReads(_b),1,reason:'Full sheet reuses cached feature detail');
        expect(controller.camera.center,beforeFullCenter);
        expect(reads(),beforeFullReads);
        // The full screen has no grip and no cross: its arrow leads to the card.
        expect(header,findsNothing);
        expect(find.byKey(const ValueKey('map-building-close')).hitTestable(),findsNothing);
        await tester.tap(find.byKey(const ValueKey('building-sheet-back')).hitTestable()); await tester.pumpAndSettle();
        expect(sheet.detent,SteriaSheetDetent.medium);
        sheet.showCompact(); await tester.pumpAndSettle();
        expect(sheet.detent,SteriaSheetDetent.compact);
        expect(find.byKey(const ValueKey('map-zoom-in')).hitTestable(), findsOneWidget);
        expect(session.current!.settled.value,isFalse);
        expect(tabBarVisible(),isTrue);
        expectPartialTitle('Верхний Б, 12');
        // Beside the grip the capsule is not dead: a tap opens the card.
        await tester.tapAt(Offset(rootRect.center.dx-72,tester.getRect(find.byKey(const ValueKey('map-building-short-title'))).top+4));
        await tester.pumpAndSettle();
        expect(sheet.detent,SteriaSheetDetent.medium);
        sheet.showCompact(); await tester.pumpAndSettle();
        await tester.tap(header); await tester.pumpAndSettle();
        expect(sheet.detent,SteriaSheetDetent.medium);
        expect(tabBarVisible(),isFalse);
        final gesture=await tester.startGesture(tester.getCenter(header));
        await gesture.moveBy(const Offset(0,35)); await tester.pump();
        await gesture.cancel(); await tester.pumpAndSettle();
        expect(sheet.detent,SteriaSheetDetent.half);
        await close(); await settle();
        expect(sheet.detent,SteriaSheetDetent.closed);
        expect(poly(_b).borderStrokeWidth,oldB.borderStrokeWidth);
        expect(reads(),initialReads);
        // The building sheet has a cross (owner, 1 January 2027), in both
        // floating positions; an empty place on the map closes it as well.
        await tapPoint(upperB); await settle();
        await tester.tap(find.byKey(const ValueKey('map-building-close'))); await settle();
        expect(sheet.detent,SteriaSheetDetent.closed);
        await tapPoint(upperB); await settle();
        sheet.showCompact(); await settle();
        await tester.tap(find.byKey(const ValueKey('map-building-short-close'))); await settle();
        expect(sheet.detent,SteriaSheetDetent.closed);
        await tapPoint(upperB); await settle();
        expect(sheet.detent,SteriaSheetDetent.half);
        await tester.tapAt(empty); await settle();
        expect(sheet.detent,SteriaSheetDetent.closed);
        expect(reads(),initialReads);
        // A co-located pair cannot be silently resolved by layer paint order.
        await tapPoint(markerPoint); await settle();
        expect(find.text('Несколько зданий'),findsOneWidget);
        expect(session.ambiguous,isTrue);
        expect(session.layout!.positions, isNot(contains(SteriaSheetDetent.full)));
        expect(detailReads(_d),0);
        expect(detailReads(_e),0);
        // Explicitly choose the exact named row rather than guessing a tie.
        await tester.tap(find.byKey(const ValueKey('map-choose-$_d'))); await settle();
        expectPartialTitle('Точка Г, 9');
        expect(detailReads(_d),1);
        expect(detailReads(_e),0);
        await close(); await settle();
        final beforeLower=reads(); final oldCenter=controller.camera.center;
        await tapPoint(lower); // selected building is under the new half sheet
        expect(poly(_c).borderStrokeWidth,greaterThan(oldA.borderStrokeWidth));
        if(!reduced){ await tester.pump(const Duration(milliseconds:100)); expect(reads(),beforeLower); }
        await settle();
        expectPartialTitle('Нижний В');
        expect(controller.camera.center,isNot(oldCenter));
        // The corrected camera stays inside the squares already loaded.
        expect(reads(),beforeLower);
        // After automatic camera correction, close and physically hit the
        // same now-visible polygon, not its old screen position or list row.
        await close(); await settle();
        expect(sheet.detent,SteriaSheetDetent.closed);
        expect(poly(_c).borderStrokeWidth,oldA.borderStrokeWidth);
        final afterClose=reads(); final correctedCenter=controller.camera.center;
        await tapPoint(lower); await settle();
        expectPartialTitle('Нижний В');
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
            tester.semantics.tap(find.semantics.byLabel('Фильтры'));
            await tester.pumpAndSettle();
            tester.semantics.tap(find.semantics.byLabel(listLabel));
            await tester.pumpAndSettle();
          } else {
            await pressNamed('Фильтры', i==1 ? LogicalKeyboardKey.enter : LogicalKeyboardKey.space);
            await pressNamed(listLabel, i==1 ? LogicalKeyboardKey.enter : LogicalKeyboardKey.space);
          }
          expect(find.text('Объекты в этой области'),findsWidgets);
          final row = find.semantics.byLabel(rowLabel);
          expect(row.evaluate(),hasLength(1));
          expect(row.evaluate().single.getSemanticsData().hasAction(SemanticsAction.tap),isTrue);
          if(i==0) { tester.semantics.tap(row); await settle(); }
          else { await pressNamed(rowLabel, i==1 ? LogicalKeyboardKey.enter : LogicalKeyboardKey.space); }
          expectPartialTitle('Нижний В');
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
        _expectUnobstructed(tester,tester.getRect(map),tester.getTopLeft(map)+points.empty);
        final gestureMap=await tester.startGesture(tester.getTopLeft(map)+points.empty);
        await gestureMap.moveBy(const Offset(65,0)); await tester.pump();
        await gestureMap.up(); await settle();
        expectPartialTitle('Нижний В');
        expect(sheet.detent,SteriaSheetDetent.half);
        expect(reads(), inInclusiveRange(beforeDrag, beforeDrag+1));
        await close(); await settle();
        final beforeZoom=reads(); final zoom=controller.camera.zoom;
        await tester.tap(find.byKey(const ValueKey('map-zoom-in')));
        if (!reduced) await tester.pump(const Duration(milliseconds:50));
        await tester.tap(find.byKey(const ValueKey('map-zoom-out')));
        if (!reduced) await tester.pump(const Duration(milliseconds:50));
        await tester.tap(find.byKey(const ValueKey('map-zoom-out')));
        await settle();
        expect(controller.camera.zoom,closeTo(zoom-1,.01));
        // New or outdated squares at most, each of them once.
        List<String> squares(Iterable<http.Request> all)=>[for(final r in all)
          if(r.url.path=='/v1/map/features')r.url.queryParameters['bbox']!];
        final added=squares(requests).skip(beforeZoom).toList();
        expect(added.toSet(),hasLength(added.length));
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
          expect(session.layout!.positions,isNot(contains(SteriaSheetDetent.medium)));
          expect(session.layout!.resolve(sheet.detent),SteriaSheetDetent.full);
          expect(sheet.heightFraction,closeTo(1,.03));
          expect(session.current!.settled.value,isTrue);
          expect(find.byType(BuildingCardLoader),findsOneWidget);
          expect(find.text('Нижний В'),findsWidgets);
          // No room for the card here: the arrow leads to the short capsule.
          await tester.tap(find.byKey(const ValueKey('building-sheet-back')).hitTestable()); await settle();
          expect(session.layout!.resolve(sheet.detent),SteriaSheetDetent.compact);
          await close(); await settle();
        }
        expect(detailReads(_a),1);
        expect(detailReads(_b),1);
        expect(detailReads(_c),1,reason:'Reopening same exact contour/keyboard row reuses read');
        expect(detailReads(_d),1);
        expect(detailReads(_e),0);
        expect(requests.where((r)=>r.method!='GET'),isEmpty);
        expect(tester.takeException(),isNull);
      },()=>MockClient((r)async {
        requests.add(r);
        if(r.url.path=='/v1/map/features') return fixture.jsonResponse(supplied);
        if(r.url.path.startsWith('/v1/feature/')){
          final id=r.url.pathSegments.last;
          final feature=(supplied['features'] as List).cast<Map<String,dynamic>>().firstWhere((f)=>f['id']==id);
          final props=feature['properties'] as Map<String,dynamic>;
          return fixture.jsonResponse({'city':'msk','id':id,'name':props['name'],
            'address':props['address'],'status':'known','house':{
              'city_id':'msk','feature_id':id,'r_name':props['name'],'r_adress':props['address'],'r_years_string':'1912',
            }});
        }
        return fixture.response(r);
      }));
    });
  }
}
