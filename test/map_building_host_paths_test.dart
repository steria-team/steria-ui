import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/api/owner_http.dart';
import 'package:steriaf/app_version.dart';
import 'package:steriaf/main.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/city_sheet_shell.dart';
import 'package:steriaf/ui/widgets/map_building_sheet.dart';
import 'package:steriaf/ui/widgets/steria_sheet.dart';
import 'package:steriaf/ui/widgets/building_sheet_full_body.dart';
import 'launch.dart';
import 'building_detail_navigation.dart';
import 'metropolises_test.dart' as fixture;

const _a='spb-osm-way-90001',_b='spb-osm-way-90002';
const _nameA='Точный первый дом',_nameB='Точный второй дом';
const _architect='Монферран О.',_work='Другой дом архитектора';
final _center=LatLng(City.spb.lat,City.spb.lon);
Map<String,Object> _point(String id,String name,LatLng at)=>{
  'type':'Feature','id':id,'properties':{'name':name,'address':'Улица, 1','has_meaningful_info':true,'source':'OpenStreetMap'},
  'geometry':{'type':'Point','coordinates':[at.longitude,at.latitude]}};
Map<String,Object> _house(String id,String name,LatLng at)=>{'city_id':'spb','feature_id':id,
  'r_name':name,'r_adress':'190000, г.Санкт-Петербург, Новая улица, дом 1, литера А','r_architect':_architect,
  'r_years_string':'1912','r_style':'Модерн','lat':at.latitude,'lon':at.longitude};
http.Response _json(Object value,[int status=200])=>http.Response.bytes(utf8.encode(json.encode(value)),status,
  headers:{'content-type':'application/json; charset=utf-8'});

void _initial() => SharedPreferences.setMockInitialValues({'appearance.design':'glass','appearance.animations':false,
  'location.city':'spb','location.cities':json.encode(fixture.catalog())});
Finder _map()=>find.descendant(of:find.byType(CityMapPage),matching:find.byType(FlutterMap));
Future<MapController> _openMap(WidgetTester tester,{double width=390}) async {
  await launch(tester,width:width,loadCities:true);
  await tester.tap(find.text('Карта').last);await tester.pumpAndSettle();
  final controller=tester.widget<FlutterMap>(_map()).mapController!;
  controller.move(_center,17.5);await tester.pump(const Duration(milliseconds:350));await tester.pumpAndSettle();
  return controller;
}
Future<void> _reloadMap(WidgetTester tester,MapController controller)async{
  controller.move(_center,18);await tester.pump(const Duration(milliseconds:350));await tester.pumpAndSettle();
}
MapBuildingSheetSession _session(WidgetTester tester)=>CitySheetScope.maybeOf(tester.element(_map()))!.coordinator.building!;
LatLng _safePoint(WidgetTester tester,MapController controller){
  final root=find.byType(CitySheetShell),rootRect=tester.getRect(root),mapRect=tester.getRect(_map());
  final context=tester.element(root),safe=MediaQuery.paddingOf(context);
  final layout=mapBuildingSheetLayout(context,available:rootRect.height-safe.top,
    compactBottom:tester.widget<CitySheetShell>(root).tabBottom+8,partialBottom:safe.bottom+8,ambiguous:false);
  final sheetTop=rootRect.bottom-layout.mediumEdge-mapRect.top;
  final top=tester.getRect(find.byKey(const ValueKey('map-status-pane'))).bottom-mapRect.top;
  final y=sheetTop-70;
  expect(y,greaterThan(top+24));
  return controller.camera.withPosition(center:_center,zoom:18).screenOffsetToLatLng(Offset(mapRect.width*.22,y));
}

void main(){
  for(final design in ['classic','glass']) {
    for(final bootstrap in [false,true]) {
    testWidgets('$design ${bootstrap?'production /map':'tab'} map Escape returns expanded scrolled biography sources at 320px enlarged text', (tester) async {
      SharedPreferences.setMockInitialValues({'appearance.design':design,'appearance.animations':false,
        'location.city':'spb','location.cities':json.encode(fixture.catalog()),
        'account.session':'fixture-owner','onboarding.seen':true,'release.seenVersion':appVersion});
      tester.platformDispatcher.textScaleFactorTestValue=1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(() {OwnerAccessTransport.active?.revoke();OwnerAccessTransport.active=null;});
      var point=_center;
      final calls=<http.Request>[];
      await http.runWithClient(()async{
        late final MapController controller;
        if(bootstrap){
          tester.view.physicalSize=const Size(320,844);
          tester.view.devicePixelRatio=1;
          addTearDown(tester.view.reset);
          tester.platformDispatcher.defaultRouteNameTestValue='/map';
          addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
          await tester.pumpWidget(await prepareSteriaApp(Uri.parse('http://localhost/#/map')));
          await tester.pumpAndSettle();
          expect(OwnerAccessTransport.active!.isOpen,isTrue);
          controller=tester.widget<FlutterMap>(_map()).mapController!;
          controller.move(_center,17.5);
          await tester.pump(const Duration(milliseconds:350));
          await tester.pumpAndSettle();
        } else {
          controller=await _openMap(tester,width:320);
        }
        point=_safePoint(tester,controller);
        await _reloadMap(tester,controller);
        final marker=find.byKey(const ValueKey('feature-$_a'));
        expect(marker.hitTestable(),findsOneWidget);
        await tester.tap(marker);
        await tester.pump(const Duration(milliseconds:151));
        await tester.pumpAndSettle();
        final session=_session(tester);
        expect(session.sheet.detent,SteriaSheetDetent.medium);
        await tester.tap(find.byKey(const ValueKey('steria-sheet-detent')));
        await tester.pumpAndSettle();
        expect(session.sheet.detent,SteriaSheetDetent.full);
        final original=session.current!;
        final architect=find.text(_architect);
        await revealBuildingFact(tester,architect);
        await tester.tap(architect);
        await tester.pumpAndSettle();
        final expand=find.text('Читать полностью');
        await revealBuildingFact(tester,expand);
        await tester.tap(expand);
        await tester.pumpAndSettle();
        final sources=find.text('Источники');
        await revealBuildingFact(tester,sources);
        expect(session.fullAtTop,isFalse);
        final biographyScroll=Scrollable.of(tester.element(sources)).position;
        final biographyOffset=biographyScroll.pixels;
        await tester.tap(sources);
        await tester.pumpAndSettle();
        expect(find.text('Источники биографии'),findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Источники биографии'),findsNothing);
        expect(find.text('Свернуть'),findsOneWidget);
        expect(session.fullAtTop,isFalse);
        expect(biographyScroll.pixels,closeTo(biographyOffset,1));
        expect(session.current,same(original));
        expect(session.sheet.detent,SteriaSheetDetent.full);
        final work=find.widgetWithText(SteriaPressable,_work);
        await revealBuildingFact(tester,work);
        await tester.tap(work);
        await tester.pumpAndSettle();
        expect(session.history.single,same(original));
        expect(session.current!.seed.name,_work);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(session.current,same(original));
        expect(session.history,isEmpty);
        expect(find.text('Свернуть'),findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(BuildingSheetFullBody),findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(session.sheet.detent,SteriaSheetDetent.medium);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(session.active,isFalse);
        expect(calls.every((r)=>r.method=='GET'),isTrue);
        expect(tester.takeException(),isNull);
      },()=>MockClient((r)async{
        calls.add(r);
        if(r.url.path=='/v1/auth')return _json({'providers':['yandex'],'guest_read_only':true});
        if(r.url.path=='/v1/auth/owner')return _json({'owner':true});
        if(r.url.path=='/v1/map/features')return _json({'features':[_point(_a,_nameA,point)]});
        if(r.url.path=='/v1/feature/$_a')return _json({'city':'spb','id':_a,'status':'known','house':_house(_a,_nameA,point)});
        if(r.url.path=='/v1/architect/biography')return _json({'full_name':_architect,
          'text':List.generate(8,(index)=>'Архитектор изучал городскую среду, проектировал общественные здания и жилые дома. Сохранившиеся документы описывают его работу и обстоятельства строительства.').join('\n\n'),
          'sources':['https://a.example/biography']});
        if(r.url.path=='/v1/architect')return _json({'works':[{'r_name':_work,'r_adress':'190000, г.Санкт-Петербург, Новая улица, дом 2, литера А',
          'r_architect':_architect,'r_years_string':'1913','lat':point.latitude+.0003,'lon':point.longitude+.0003}]});
        if(r.url.path=='/v1/house/nearby')return _json({'house':_house(_a,_nameA,point),'nearby':[]});
        return fixture.response(r);
      }));
    });
    }
  }

  testWidgets('physical tied marker shows ambiguous medium and compact; landscape keeps real choice rows', (tester)async{
    _initial();var point=_center;
    final calls=<http.Request>[];
    await http.runWithClient(()async{
      final controller=await _openMap(tester);point=_safePoint(tester,controller);await _reloadMap(tester,controller);
      final target=find.byKey(const ValueKey('feature-$_b'));
      expect(target.hitTestable(),findsOneWidget);await tester.tap(target);await tester.pumpAndSettle();
      final session=_session(tester),handle=find.byKey(const ValueKey('steria-sheet-detent'));
      expect(session.ambiguous,isTrue);expect(session.sheet.detent,SteriaSheetDetent.medium);
      expect(find.text('Несколько зданий'),findsOneWidget);
      expect(find.widgetWithText(ListTile,_nameA),findsOneWidget);expect(find.widgetWithText(ListTile,_nameB),findsOneWidget);
      expect(calls.where((r)=>r.url.path.startsWith('/v1/feature/')),isEmpty);
      await tester.tap(handle);await tester.pumpAndSettle();
      expect(session.sheet.detent,SteriaSheetDetent.compact);expect(find.text('Несколько зданий'),findsOneWidget);
      expect(find.widgetWithText(ListTile,_nameA),findsNothing);expect(find.widgetWithText(ListTile,_nameB),findsNothing);
      await tester.tap(handle);await tester.pumpAndSettle();
      expect(session.sheet.detent,SteriaSheetDetent.medium);
      tester.view.physicalSize=const Size(844,390);await tester.pumpAndSettle();
      expect(session.layout!.positions,[SteriaSheetDetent.closed,SteriaSheetDetent.compact]);
      expect(session.layout!.resolve(session.sheet.detent),SteriaSheetDetent.compact);
      final choice=find.widgetWithText(ListTile,_nameB);
      expect(choice,findsOneWidget);await tester.ensureVisible(choice);await tester.pumpAndSettle();
      expect(choice.hitTestable(),findsOneWidget);await tester.tap(choice);
      await tester.pump(const Duration(milliseconds:151));await tester.pumpAndSettle();
      expect(session.ambiguous,isFalse);expect(session.current!.seed.featureId,_b);
      expect(calls.where((r)=>r.url.path=='/v1/feature/$_a'),isEmpty);
      expect(calls.where((r)=>r.url.path=='/v1/feature/$_b'),hasLength(1));
      expect(calls.every((r)=>r.method=='GET'),isTrue);expect(tester.takeException(),isNull);
    },()=>MockClient((r)async{calls.add(r);if(r.url.path=='/v1/map/features')return _json({'features':[_point(_a,_nameA,point),_point(_b,_nameB,point)]});
      if(r.url.path=='/v1/feature/$_b')return _json({'city':'spb','id':_b,'status':'known','house':_house(_b,_nameB,point)});
      if(r.url.path=='/v1/house/nearby')return _json({'nearby':[]});return fixture.response(r);}));
  });

  testWidgets('full map architect step loads, retries, opens exact legacy work and returns through internal history', (tester)async{
    _initial();var point=_center;
    final calls=<http.Request>[],architectCalls=<http.Request>[];
    final first=Completer<http.Response>();
    await http.runWithClient(()async{
      final controller=await _openMap(tester);point=_safePoint(tester,controller);await _reloadMap(tester,controller);
      final target=find.byKey(const ValueKey('feature-$_a'));
      expect(target.hitTestable(),findsOneWidget);await tester.tap(target);
      await tester.pump(const Duration(milliseconds:151));await tester.pumpAndSettle();
      final session=_session(tester);
      expect(session.current!.seed.featureId,_a);
      await tester.tap(find.byKey(const ValueKey('steria-sheet-detent')));await tester.pumpAndSettle();
      expect(session.current!.settled.value,isTrue);expect(session.sheet.detent,SteriaSheetDetent.full);
      final original=session.current!,scroll=original.fullScroll!;
      expect(scroll.hasClients,isTrue);expect(scroll.position.maxScrollExtent,greaterThan(40));
      scroll.jumpTo(math.min(160.0,scroll.position.maxScrollExtent));await tester.pumpAndSettle();
      expect(session.fullAtTop,isFalse);
      final priorScroll=scroll.offset;
      await tester.dragFrom(const Offset(120,500),const Offset(0,45));await tester.pumpAndSettle();
      expect(session.sheet.detent,SteriaSheetDetent.full,reason:'Scrolled card consumes body drag without collapsing');
      expect(scroll.offset,lessThan(priorScroll));
      final architect=find.text(_architect);
      await revealBuildingFact(tester,architect);
      expect(architect.hitTestable(),findsOneWidget);final retainedOffset=scroll.offset;
      await tester.tap(architect);await tester.pump();await tester.pump(const Duration(milliseconds:16));await tester.pump();
      expect(find.byType(ArchitectWorksLoader),findsOneWidget);
      expect(find.byType(CupertinoActivityIndicator),findsWidgets);expect(find.text('Загружаем работы'),findsOneWidget);expect(architectCalls,hasLength(1));
      first.complete(http.Response('',500));await tester.pumpAndSettle();
      final retry=find.text('Не удалось загрузить работы. Повторить');await revealBuildingFact(tester,retry);expect(retry.hitTestable(),findsOneWidget);
      await tester.tap(retry);await tester.pumpAndSettle();
      expect(architectCalls,hasLength(2));
      expect(architectCalls.every((r)=>r.method=='GET'&&r.url.queryParameters['name']==_architect),isTrue);
      final work=find.widgetWithText(SteriaPressable,_work);await revealBuildingFact(tester,work);expect(work.hitTestable(),findsOneWidget);
      await tester.tap(work);await tester.pumpAndSettle();
      expect(session.history.single,same(original));expect(original.settled.value,isFalse);
      expect(session.current!.settled.value,isTrue);expect(session.current!.seed.name,_work);
      expect(session.current!.seed.featureId,isNull);expect(session.current!.seed.legacyId,isNotNull);
      expect(find.byType(CityMapPage),findsOneWidget);expect(find.byType(MapBuildingSheetHost),findsOneWidget);
      expect(find.byType(BuildingSheetFullBody),findsOneWidget);
      final back=find.byKey(const ValueKey('building-sheet-back')).hitTestable();
      expect(back.hitTestable(),findsOneWidget);await tester.tap(back);await tester.pumpAndSettle();
      expect(session.current,same(original));expect(session.history,isEmpty);expect(original.settled.value,isTrue);
      expect(find.byType(ArchitectWorksLoader),findsOneWidget);expect(work,findsOneWidget);
      final sources=find.text('Источники');await revealBuildingFact(tester,sources);
      await tester.tap(sources);await tester.pumpAndSettle();
      expect(find.text('Источники биографии'),findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);await tester.pumpAndSettle();
      expect(find.text('Источники биографии'),findsNothing);
      expect(find.byType(ArchitectWorksLoader),findsOneWidget);
      expect(session.current,same(original));expect(session.sheet.detent,SteriaSheetDetent.full);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);await tester.pumpAndSettle();
      expect(find.byType(BuildingSheetFullBody),findsOneWidget);expect(find.byType(CityMapPage),findsOneWidget);
      expect(scroll.offset,closeTo(retainedOffset,1));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);await tester.pumpAndSettle();
      expect(session.sheet.detent,SteriaSheetDetent.medium);expect(session.current,same(original));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);await tester.pumpAndSettle();
      expect(session.active,isFalse);expect(find.byType(CityMapPage),findsOneWidget);
      expect(calls.where((r)=>r.url.path.startsWith('/v1/feature/')),hasLength(1));
      expect(calls.every((r)=>r.method=='GET'),isTrue);expect(tester.takeException(),isNull);
    },()=>MockClient((r)async{calls.add(r);
      if(r.url.path=='/v1/map/features')return _json({'features':[_point(_a,_nameA,point)]});
      if(r.url.path=='/v1/feature/$_a')return _json({'city':'spb','id':_a,'status':'known','house':_house(_a,_nameA,point)});
      if(r.url.path=='/v1/architect/biography')return _json({'full_name':_architect,'text':'Проверенная биография','sources':['https://a.example/biography']});
      if(r.url.path=='/v1/architect'){architectCalls.add(r);if(architectCalls.length==1)return first.future;
        return _json({'works':[{'r_name':_work,'r_adress':'190000, г.Санкт-Петербург, Новая улица, дом 2, литера А',
          'r_architect':_architect,'r_years_string':'1913','lat':point.latitude+.0003,'lon':point.longitude+.0003}]});}
      if(r.url.path=='/v1/house/nearby')return _json({'house':_house(_a,_nameA,point),'nearby':[]});
      return fixture.response(r);}));
  });
  testWidgets('account expiry removes retained card immediately and rejects old in-flight scope', (tester)async{
    SharedPreferences.setMockInitialValues({'appearance.design':'glass','appearance.animations':false,
      'location.city':'spb','location.cities':jsonEncode(fixture.catalog()),'account.session':'fixture-owner'});
    var point=_center;final pending=Completer<http.Response>();var reads=0;
    await http.runWithClient(()async{
      final controller=await _openMap(tester);point=_safePoint(tester,controller);await _reloadMap(tester,controller);
      final target=find.byKey(const ValueKey('feature-$_a'));
      await tester.tap(target);await tester.pump(const Duration(milliseconds:151));await tester.pump();
      expect(reads,1);expect(find.byType(MapBuildingSheetHost),findsOneWidget);
      final account=tester.element(find.byType(CityMapPage)).read<AccountCubit>();
      await account.expired();await tester.pumpAndSettle();
      expect(find.byType(MapBuildingSheetHost),findsNothing);
      pending.complete(_json({'city':'spb','id':_a,'status':'known','house':_house(_a,_nameA,point)}));
      await tester.pumpAndSettle();
      expect(find.byType(MapBuildingSheetHost),findsNothing);
      expect(reads,1);expect(tester.takeException(),isNull);
    },()=>MockClient((r)async{
      if(r.url.path=='/v1/map/features')return _json({'features':[_point(_a,_nameA,point)]});
      if(r.url.path=='/v1/feature/$_a'){reads++;return pending.future;}
      expect(r.method,'GET');return fixture.response(r);
    }));
  });

  testWidgets('map tab remount reuses unchanged exact JSON; committed fact while Search active refreshes only that ID', (tester)async{
    _initial();var point=_center;var reads=0;
    await http.runWithClient(()async{
      final controller=await _openMap(tester);point=_safePoint(tester,controller);await _reloadMap(tester,controller);
      final cities=tester.element(find.byType(CityMapPage)).read<CityCubit>();
      Future<void> pick()async{
        final marker=find.byKey(const ValueKey('feature-$_a'));
        expect(marker.hitTestable(),findsOneWidget);await tester.tap(marker);
        await tester.pump(const Duration(milliseconds:151));await tester.pumpAndSettle();
        expect(tester.widget<Text>(find.byKey(const ValueKey('map-building-title'))).data,_nameA);
      }
      Future<void> leave()async{
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);await tester.pumpAndSettle();
        await tester.tap(find.text('Поиск').last);await tester.pumpAndSettle();
        expect(find.byType(CityMapPage),findsNothing);
      }
      Future<void> returnMap()async{
        await tester.tap(find.text('Карта').last);await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds:350));await tester.pumpAndSettle();
      }
      await pick();expect(reads,1);await leave();await returnMap();
      await pick();expect(reads,1);await leave();
      cities.notifyCommittedBuildingFacts('spb',_a,'new-exact-year');
      await tester.pump();await returnMap();await pick();expect(reads,2);
      expect(tester.takeException(),isNull);
    },()=>MockClient((r)async{
      if(r.url.path=='/v1/map/features')return _json({'features':[_point(_a,_nameA,point)]});
      if(r.url.path=='/v1/feature/$_a'){reads++;return _json({'city':'spb','id':_a,'status':'known','house':_house(_a,_nameA,point)});}
      expect(r.method,'GET');return fixture.response(r);
    }));
  });

}
