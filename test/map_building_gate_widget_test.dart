import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/building_sheet_card_presentation.dart';
import 'package:steriaf/ui/widgets/building_sheet_navigation.dart';
import 'package:steriaf/ui/widgets/copy_address.dart';
import 'package:steriaf/ui/widgets/house_surroundings.dart';
import 'package:steriaf/ui/widgets/map_building_preview.dart';
import 'package:steriaf/ui/widgets/map_building_read.dart';
import 'launch.dart';
import 'metropolises_test.dart' as fixture;

const _house = HouseData(name:'Точный дом',address:'Новая улица, 1',
  year:'1912',style:'Модерн',architect:'А. Архитектор',
  legacyId:'46c21a0ced64be76',lat:59.93,lon:30.3);
const _nearbyName='Точный соседний дом';
final _answer={'house':{'r_name':_house.name,'r_adress':_house.address,'lat':59.93,'lon':30.3},
  'nearby':[{'r_name':_nearbyName,'r_adress':'Новая улица, 2','lat':59.9304,'lon':30.3001,'distance_m':45}]};
http.Response _json(Object value,[int status=200])=>http.Response.bytes(utf8.encode(json.encode(value)),status,
  headers:{'content-type':'application/json; charset=utf-8'});

void main(){
  setUp(()=>SharedPreferences.setMockInitialValues({}));
  testWidgets('nearby gate blocks initial and hidden retries, retains exact memo and switches listenable', (tester) async {
    final first=ValueNotifier<bool>(false),second=ValueNotifier<bool>(false);
    final memo=HouseSurroundingsMemo(),fresh=HouseSurroundingsMemo();
    final calls=<http.Request>[];
    var fail=true;
    AsyncSnapshot<HouseSurroundings>? latest;
    VoidCallback? retry;
    Widget widget(ValueNotifier<bool>? gate,HouseSurroundingsMemo value,{String key='a'})=>MaterialApp(
      home:Scaffold(body:HouseSurroundingsLoader(key:ValueKey(key),house:_house,memo:value,readGate:gate,
        builder:(_,snapshot,action){latest=snapshot;retry=action;return const SizedBox();})));
    await http.runWithClient(()async{
      await tester.pumpWidget(widget(first,memo));await tester.pumpAndSettle();
      expect(calls,isEmpty);expect(latest!.connectionState,ConnectionState.none);
      retry!();await tester.pumpAndSettle();expect(calls,isEmpty);
      first.value=true;await tester.pumpAndSettle();
      expect(calls,hasLength(1));expect(latest!.hasError,isTrue);
      expect(calls.single.method,'GET');expect(calls.single.url.queryParameters['address'],_house.fullAddress);
      first.value=false;await tester.pump();retry!();await tester.pumpAndSettle();
      expect(calls,hasLength(1),reason:'A hidden failing request cannot be retried');
      first.value=true;await tester.pumpAndSettle();expect(calls,hasLength(1));
      fail=false;retry!();await tester.pumpAndSettle();
      expect(calls,hasLength(2));expect(latest!.data!.nearby.single.house.name,_nearbyName);
      first.value=false;await tester.pumpWidget(widget(second,memo));await tester.pumpAndSettle();
      first.value=true;await tester.pumpAndSettle();expect(calls,hasLength(2));
      second.value=true;await tester.pumpAndSettle();expect(calls,hasLength(2));
      // Rebuild an entirely new loader; the owning route memo still prevents
      // a duplicate GET when full content returns after an internal step.
      await tester.pumpWidget(widget(second,memo,key:'b'));await tester.pumpAndSettle();
      expect(calls,hasLength(2));expect(latest!.data!.nearby.single.house.name,_nearbyName);
      second.value=false;await tester.pumpWidget(widget(second,fresh,key:'b'));await tester.pumpAndSettle();
      expect(calls,hasLength(2));expect(latest!.connectionState,ConnectionState.none);
      retry!();await tester.pumpAndSettle();expect(calls,hasLength(2));
      second.value=true;await tester.pumpAndSettle();expect(calls,hasLength(3));
      await tester.pumpWidget(const SizedBox());await tester.pumpAndSettle();
      second.value=false;second.value=true;await tester.pump();expect(calls,hasLength(3));
      expect(tester.takeException(),isNull);
    },()=>MockClient((r)async{if(r.url.path!='/v1/house/nearby')return http.Response('',404);
      calls.add(r);return _json(_answer,fail?500:200);}));
    first.dispose();second.dispose();
  });

  for(final design in ['glass','classic']){
    testWidgets('$design medium address heading is part of one exact copy target and adapts to large text', (tester) async {
      SharedPreferences.setMockInitialValues({'appearance.design':design,'appearance.animations':false});
      final scroll=ScrollController();
      final copied=<String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,(call)async{
        if(call.method=='Clipboard.setData')copied.add((call.arguments as Map)['text'] as String);
        return null;
      });
      addTearDown(()=>tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,null));
      const house=HouseData(name:'Отдельное название',address:'Очень длинный адрес, дом 6, строение 1',cityId:'msk',year:'1912');
      await http.runWithClient(()async{
        await launch(tester,width:320);
        final ctx=tester.element(find.byType(Scaffold).first);
        Navigator.of(ctx).push(MaterialPageRoute(builder:(context)=>MediaQuery(
          data:MediaQuery.of(context).copyWith(textScaler:const TextScaler.linear(1.5)),
          child:Scaffold(body:MapBuildingPreview(snapshot:const MapBuildingReadSnapshot(seed:house,status:MapBuildingReadStatus.ready),
            compact:false,scroll:scroll,expand:(){},retry:(){})))));
        await tester.pumpAndSettle();
        final copy=find.byKey(const ValueKey('house-copy-address'));
        final label=find.text('Адрес'),address=find.text(house.fullAddress);
        expect(find.byType(CopyAddressValue),findsOneWidget);
        expect(label,findsOneWidget);expect(address,findsOneWidget);
        expect(find.descendant(of:copy,matching:label),findsOneWidget);
        expect(find.descendant(of:copy,matching:address),findsOneWidget);
        final target=tester.getRect(copy),heading=tester.getRect(label),value=tester.getRect(address);
        expect(target.width,greaterThanOrEqualTo(44));expect(target.height,greaterThanOrEqualTo(44));
        expect(heading.bottom,lessThanOrEqualTo(value.top+1));
        expect(target.contains(heading.center),isTrue);expect(target.contains(value.center),isTrue);
        expect(heading.left,closeTo(value.left,1));
        final icon=find.descendant(of:copy,matching:find.byIcon(Icons.copy));
        expect(tester.getCenter(icon).dy,closeTo((heading.top+value.bottom)/2,1));
        await tester.tap(label);await tester.pump();expect(copied,[house.fullAddress]);
        await tester.pump(const Duration(seconds:2));
        expect(tester.takeException(),isNull);
        Navigator.of(ctx).pop();await tester.pumpAndSettle();
      },()=>MockClient((r)async=>fixture.response(r)));
      scroll.dispose();
    });
  }

  testWidgets('Classic full sheet nearby opens exact house through sheet callback not another page route', (tester) async {
    SharedPreferences.setMockInitialValues({'appearance.design':'classic','appearance.animations':false,
      'location.city':'spb','location.cities':json.encode(fixture.catalog())});
    final scroll=ScrollController(),full=ValueNotifier<bool>(true);
    final opened=<HouseData>[],calls=<http.Request>[];
    final presentation=BuildingSheetCardPresentation(scroll:scroll,fullSettled:full,
      openBuilding:opened.add,openArchitect:(_,__,___){});
    await http.runWithClient(()async{
      await launch(tester,loadCities:true,width:390);
      final context=tester.element(find.byType(Scaffold).first);
      Navigator.of(context).push(MaterialPageRoute(builder:(_)=>Scaffold(body:BuildingSheetNavigator(
        rootTitle:_house.name,fullSettled:full,root:(_)=>HousePage(houseData:_house,sheet:presentation)))));
      await tester.pumpAndSettle();
      final page=find.byType(HousePage),originalRoute=ModalRoute.of(tester.element(page));
      final neighbor=find.text(_nearbyName);
      await tester.scrollUntilVisible(neighbor,240,scrollable:find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(neighbor.hitTestable(),findsOneWidget);
      expect(calls,hasLength(1));expect(calls.single.method,'GET');
      await tester.tap(neighbor);await tester.pumpAndSettle();
      expect(opened,hasLength(1));expect(opened.single.name,_nearbyName);
      expect(opened.single.fullAddress,contains('Новая улица'));
      expect(page,findsOneWidget);expect(tester.widget<HousePage>(page).houseData.name,_house.name);
      expect(ModalRoute.of(tester.element(page)),same(originalRoute));
      expect(calls,hasLength(1));expect(tester.takeException(),isNull);
      Navigator.of(context).pop();await tester.pumpAndSettle();
    },()=>MockClient((r)async{if(r.url.path=='/v1/house/nearby'){calls.add(r);return _json(_answer);}
      return fixture.response(r);}));
    scroll.dispose();full.dispose();
  });
}
