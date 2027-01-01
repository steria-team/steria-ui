import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/widgets/geometry_canary_panel.dart';
import 'package:steriaf/ui/widgets/osm_evidence_panel.dart';
import 'package:steriaf/ui/widgets/feature_photo_panel.dart';
import 'package:steriaf/ui/widgets/card_completion.dart';
import 'geometry_canary_test.dart' as canary;
import 'metropolises_test.dart' as fixture;

Widget _offstage(ValueNotifier<bool>? gate,Widget child)=>gate==null?child:ValueListenableBuilder<bool>(
  valueListenable:gate,builder:(_,shown,child)=>Offstage(offstage:!shown,child:child),child:child);
Future<void> _turn(WidgetTester tester)async{await tester.pump();await tester.pump();await tester.pump();}
Map<String,Object> _osm(String name,int node)=>{'decision':'accepted','scope':'site','name':name,
  'purpose':'amenity:cafe','address':'123 Fixture Road','locality':'Samui','source_id':'node/$node',
  'source_url':'https://www.openstreetmap.org/node/$node','snapshot':'2026-12-29T21:22:51Z','provenance':'osm','reason':'unique_public_poi_inside'};
const _firstFeature='samui-osm-way-12345',_secondFeature='samui-osm-way-23456';
void main(){
  testWidgets('owner geometry canary hides ready status and in-flight image until full; exact GET-only resume', (tester)async{
    SharedPreferences.setMockInitialValues({'account.session':'owner'});
    final account=await AccountCubit.load(),first=ValueNotifier(false),second=ValueNotifier(false);
    final requests=<http.Request>[],statusReply=Completer<http.Response>(),imageReply=Completer<http.Response>();
    final house=HouseData.fromJson(canary.house(),cityId:canary.city);
    var statuses=0,images=0;
    Widget build(ValueNotifier<bool>? gate)=>BlocProvider.value(value:account,child:MaterialApp(home:Scaffold(
      body:_offstage(gate,SingleChildScrollView(child:GeometryCanaryPanel(house:house,blocked:false,settledEntry:gate))))));
    final image=find.byKey(const ValueKey('geometry-canary-image'),skipOffstage:false);
    await http.runWithClient(()async{
      await tester.pumpWidget(build(first));await _turn(tester);expect(requests,isEmpty);
      first.value=true;await _turn(tester);expect(statuses,1);expect(images,0);
      first.value=false;await _turn(tester);
      statusReply.complete(fixture.jsonResponse(canary.status('ready')));await _turn(tester);
      await tester.pump(const Duration(seconds:7));await _turn(tester);
      expect(statuses,1);expect(images,0,reason:'Hidden ready status cannot initiate image GET');expect(image,findsNothing);
      await tester.pumpWidget(build(second));await _turn(tester);first.value=true;await _turn(tester);
      expect(statuses,1);expect(images,0,reason:'Old gate must detach');
      second.value=true;await _turn(tester);expect(statuses,2);expect(images,1);
      second.value=false;await _turn(tester);
      imageReply.complete(http.Response.bytes(canary.png,200));await _turn(tester);
      expect(image,findsNothing,reason:'Image bytes may finish but are not painted while hidden');
      await tester.pump(const Duration(seconds:7));await _turn(tester);expect(statuses,2);expect(images,1);
      second.value=true;await tester.pumpAndSettle();expect(image,findsOneWidget);
      expect(statuses,2);expect(images,1,reason:'Redisplay held image without another status or media request');
      second.value=false;await _turn(tester);second.value=true;await tester.pumpAndSettle();
      expect(statuses,2);expect(images,1);expect(requests.every((r)=>r.method=='GET'),isTrue);
      for(final r in requests){canary.checkAuthorization(r);}
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());await _turn(tester);
      // A normal page has no gate and immediately reads its saved image.
      await tester.pumpWidget(build(null));await tester.pumpAndSettle();
      expect(statuses,3);expect(images,2);expect(image,findsOneWidget);
      expect(requests.every((r)=>r.method=='GET'),isTrue);expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());await _turn(tester);
    },()=>MockClient((r)async{requests.add(r);
      if(r.url.path=='${canary.route}/status'){statuses++;if(statuses==1)return statusReply.future;return fixture.jsonResponse(canary.status('ready'));}
      if(r.url.path==canary.route&&r.method=='GET'){images++;if(images==1)return imageReply.future;return http.Response.bytes(canary.png,200);}
      return http.Response('',404);
    }));
    first.dispose();second.dispose();await account.close();
  });

  testWidgets('Samui shared OSM evidence does not load hidden or commit delayed replies, one exact GET per visible identity', (tester)async{
    final first=ValueNotifier(false),second=ValueNotifier(false);
    final requests=<http.Request>[],pending=Completer<http.Response>();
    String? latest;VoidCallback? retry;
    Widget build(String? feature,ValueNotifier<bool>? gate)=>MaterialApp(home:Scaffold(body:_offstage(gate,
      OsmEvidenceScope(feature:feature,settledEntry:gate,child:SingleChildScrollView(child:Column(children:[
        Builder(builder:(context){final scope=OsmEvidenceScope.of(context)!;latest=scope.evidence?.name;retry=scope.retry;return Text(latest??'Нет данных карты');}),
        const OsmEvidencePanel(),
      ]))))));
    await http.runWithClient(()async{
      await tester.pumpWidget(build(_firstFeature,first));await _turn(tester);expect(requests,isEmpty);
      retry!();await _turn(tester);expect(requests,isEmpty,reason:'Hidden stale retry must not dispatch');
      first.value=true;await _turn(tester);expect(requests,hasLength(1));
      first.value=false;await _turn(tester);pending.complete(fixture.jsonResponse(_osm('Скрытый ответ',111)));await _turn(tester);
      await tester.pump(const Duration(seconds:7));await _turn(tester);expect(requests,hasLength(1));
      expect(latest,isNull);expect(find.text('Скрытый ответ',skipOffstage:false),findsNothing);
      await tester.pumpWidget(build(_firstFeature,second));await _turn(tester);first.value=true;await _turn(tester);expect(requests,hasLength(1));
      second.value=true;await tester.pumpAndSettle();expect(requests,hasLength(2));expect(latest,'Проверенный объект');
      expect(find.text('Проверенный объект'),findsNWidgets(2),reason:'One request shared by title and evidence panel');
      await tester.pumpWidget(build(_firstFeature,second));await tester.pumpAndSettle();expect(requests,hasLength(2));
      second.value=false;await _turn(tester);second.value=true;await tester.pumpAndSettle();expect(requests,hasLength(2));
      second.value=false;await tester.pumpWidget(build(_secondFeature,second));await _turn(tester);
      expect(requests,hasLength(2));expect(latest,isNull,reason:'Old feature evidence must not follow the new hidden exact feature');
      second.value=true;await tester.pumpAndSettle();expect(requests,hasLength(3));expect(latest,'Другой точный объект');
      expect(find.text('Проверенный объект',skipOffstage:false),findsNothing);
      expect(requests.map((r)=>r.url.path),['/v1/feature/$_firstFeature/osm','/v1/feature/$_firstFeature/osm','/v1/feature/$_secondFeature/osm']);
      expect(requests.every((r)=>r.method=='GET'&&r.url.queryParameters['city']=='samui'&&r.headers['authorization']==null),isTrue);
      await tester.pumpWidget(const SizedBox());await _turn(tester);
      await tester.pumpWidget(build(_secondFeature,null));await tester.pumpAndSettle();
      expect(requests,hasLength(4));expect(latest,'Другой точный объект');expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());await _turn(tester);
    },()=>MockClient((r)async{requests.add(r);
      if(requests.length==1)return pending.future;
      return fixture.jsonResponse(r.url.path.contains(_firstFeature)?_osm('Проверенный объект',123):_osm('Другой точный объект',234));
    }));
    first.dispose();second.dispose();
  });

  testWidgets('purpose panel stale explicit search and status callbacks are blocked while hidden', (tester)async{
    SharedPreferences.setMockInitialValues({'account.session':'owner','location.city':'samui','location.cities':json.encode(fixture.catalog())});
    final account=await AccountCubit.load(),cities=await CityCubit.load(),gate=ValueNotifier(true);
    final requests=<http.Request>[],changed=<FeatureDetail>[];
    final house=HouseData(name:'Точный дом',address:'Адрес',cityId:'samui',featureId:fixture.id('samui'));
    final detail=FeatureDetail({'city':'samui','id':fixture.id('samui'),'status':'known','purpose_status':'not_found','purpose_search_available':true});
    await http.runWithClient(()async{
      await tester.pumpWidget(MultiBlocProvider(providers:[BlocProvider.value(value:account),BlocProvider.value(value:cities)],
        child:MaterialApp(home:Scaffold(body:_offstage(gate,FeaturePurposePanel(house:house,detail:detail,onChanged:changed.add,pollPaused:true,settledEntry:gate))))));
      await _turn(tester);
      CardAction action(String label)=>tester.widget<CardAction>(find.byWidgetPredicate((w)=>w is CardAction&&w.title==label));
      final start=action('Найти назначение').onTap,status=action('Проверить состояние назначения').onTap;
      gate.value=false;await _turn(tester);
      expect(find.text('Найти назначение').hitTestable(),findsNothing);
      // Simulate a keyboard callback queued just before collapse. The gate,
      // not Offstage alone, must reject both paid and free status requests.
      start();status();await _turn(tester);expect(requests,isEmpty);expect(changed,isEmpty);
      gate.value=true;await _turn(tester);expect(requests,isEmpty,reason:'Opening a purpose panel must not auto-start');
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());await _turn(tester);
    },()=>MockClient((r)async{requests.add(r);return http.Response('',500);}));
    gate.dispose();await account.close();await cities.close();
  });
  testWidgets('owner canary hidden HTTP failure schedules no request until full resumes', (tester)async{
    SharedPreferences.setMockInitialValues({'account.session':'owner'});
    final account=await AccountCubit.load(),full=ValueNotifier<bool>(true);
    final pending=Completer<http.Response>();var statuses=0,images=0;
    final calls=<http.Request>[];
    final house=HouseData.fromJson(canary.house(),cityId:canary.city);
    await http.runWithClient(()async{
      await tester.pumpWidget(BlocProvider.value(value:account,child:MaterialApp(home:Scaffold(
        body:_offstage(full,SingleChildScrollView(child:GeometryCanaryPanel(house:house,blocked:false,settledEntry:full)))))));
      await _turn(tester);expect(statuses,1);
      full.value=false;pending.complete(http.Response('',500));await _turn(tester);
      await tester.pump(const Duration(seconds:7));await _turn(tester);
      expect(statuses,1);expect(images,0);
      full.value=true;await tester.pumpAndSettle();expect(statuses,2);expect(images,1);
      expect(find.byKey(const ValueKey('geometry-canary-image')),findsOneWidget);
      expect(calls.every((r)=>r.method=='GET'),isTrue);expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());await _turn(tester);
    },()=>MockClient((r)async{calls.add(r);
      if(r.url.path=='${canary.route}/status'){statuses++;return statuses==1?pending.future:fixture.jsonResponse(canary.status('ready'));}
      if(r.url.path==canary.route){images++;return http.Response.bytes(canary.png,200);}
      return http.Response('',404);
    }));
    full.dispose();await account.close();
  });

}
