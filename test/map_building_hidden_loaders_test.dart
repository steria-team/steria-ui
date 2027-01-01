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
import 'package:steriaf/ui/widgets/feature_house_loader.dart';
import 'package:steriaf/ui/widgets/metropolis_house_loader.dart';
import 'package:steriaf/ui/widgets/moscow_research_panel.dart';
import 'package:steriaf/ui/widgets/house_purpose.dart';
import 'metropolises_test.dart' as fixture;

const _seedName='Исходный контур',_cached='Сохранённое здание',_hidden='Опоздавшие скрытые сведения',_resumed='Сведения после раскрытия';
const _purposePath='/v1/purpose/sheet-test';
Map<String,dynamic> _catalog()=>{'cities':[
  for(final raw in fixture.catalog()['cities'] as List)
    {...raw as Map,if(raw['id']=='msk')'research_enabled':true},
]};
http.Response _json(Object value)=>fixture.jsonResponse(value);
Map<String,dynamic> _detail(String city,String name,{bool running=false})=>{
  'city':city,'id':fixture.id(city),'name':name,'address':'Точный адрес',
  'status':running?'researching':'known','building_status':running?'researching':'known',
  'research_scope':'building','research_algorithm':'managed',
  'house':{'city_id':city,'feature_id':fixture.id(city),'r_name':name,'r_adress':'Точный адрес','r_years_string':'1912'},
};
Map<String,Object> _quota({bool unlimited=false})=>{'enabled':true,'unlimited':unlimited,'busy':false,
  'reset_at':'2027-01-02T00:00:00Z','personal_remaining':1,'global_remaining':1};
Widget _app(CityCubit cities,AccountCubit account,Widget body)=>MultiBlocProvider(providers:[
  BlocProvider.value(value:cities),BlocProvider.value(value:account),
],child:MaterialApp(home:Scaffold(body:body)));
Future<void> _turn(WidgetTester tester)async{await tester.pump();await tester.pump();await tester.pump();}
Widget _hiddenHolder(ValueNotifier<bool>? gate,Widget child)=>gate==null?child:ValueListenableBuilder<bool>(
  valueListenable:gate,builder:(_,shown,child)=>Offstage(offstage:!shown,child:child),child:child);
void main(){
  for(final city in ['samui','msk']){
    for(final cached in [true,false]){
      for(final lateFailure in [false,if(cached)true]){
      testWidgets('$city ${cached?'cached running':'initial'} detail/quota freeze offstage, drop hidden reply and resume once error=$lateFailure', (tester)async{
        SharedPreferences.setMockInitialValues({'location.city':city,'location.cities':json.encode(_catalog()),'account.session':'fixture-owner'});
        final cities=await CityCubit.load(),account=await AccountCubit.load();
        final first=ValueNotifier<bool>(false),second=ValueNotifier<bool>(false);
        final calls=<http.Request>[],details=<Completer<http.Response>>[],quotaReply=Completer<http.Response>();
        var quotas=0;String? latest;
        final seed=HouseData(name:_seedName,address:'Точный адрес',cityId:city,featureId:fixture.id(city));
        final initial=cached?FeatureDetail(_detail(city,_cached,running:true)):null;
        Widget build(ValueNotifier<bool>? gate){
          Widget display(BuildContext _,HouseData house,Widget panel,bool loading,Widget? history){latest=house.name;return Text(house.name);}
          return _app(cities,account,_hiddenHolder(gate,city=='samui'?
            FeatureHouseLoader(seed:seed,builder:display,initialDetail:initial,settledEntry:gate):
            MetropolisHouseLoader(seed:seed,builder:display,initialDetail:initial,settledEntry:gate)));
        }
        await http.runWithClient(()async{
          await tester.pumpWidget(build(first));await _turn(tester);
          expect(calls,isEmpty,reason:'An offstage previous step never loads even with cached running state');
          expect(latest,_seedName);
          first.value=true;await _turn(tester);
          expect(latest,cached?_cached:_seedName);expect(quotas,1);
          if(cached){expect(details,isEmpty);await tester.pump(const Duration(seconds:3));await _turn(tester);}
          expect(details,hasLength(1));
          first.value=false;await _turn(tester);
          final hiddenBoundary=calls.length;
          // Unlimited quota must NOT trigger the usually-following night-pilot
          // read when the card was collapsed during the quota GET.
          quotaReply.complete(_json(_quota(unlimited:true)));
          details.first.complete(lateFailure?http.Response('',500):_json(_detail(city,_hidden)));
          await _turn(tester);await tester.pump(const Duration(seconds:7));await _turn(tester);
          expect(calls,hasLength(hiddenBoundary),reason:'No detail/status/quota/media requests while gate is false');
          expect(latest,cached?_cached:_seedName);
          expect(find.text(_hidden,skipOffstage:false),findsNothing,reason:'A hidden response may not update even an offstage card');
          await tester.pumpWidget(build(second));await _turn(tester);first.value=true;await _turn(tester);
          expect(calls,hasLength(hiddenBoundary),reason:'Old gate listener must be detached');
          second.value=true;await _turn(tester);
          expect(details,hasLength(2),reason:'Exactly one fresh detail GET after resume');
          expect(quotas,greaterThanOrEqualTo(2));
          // A transient second collapse/reopen during the single new request
          // must not start a duplicate concurrent detail request.
          second.value=false;await _turn(tester);second.value=true;await _turn(tester);
          expect(details,hasLength(2));
          details.last.complete(_json(_detail(city,_resumed)));await _turn(tester);
          expect(latest,_resumed);expect(find.text(_resumed),findsOneWidget);
          await tester.pump(const Duration(seconds:7));await _turn(tester);expect(details,hasLength(2));
          expect(calls.where((r)=>r.method!='GET'||r.url.path.startsWith('/v1/photo/')||r.url.path.startsWith('/v1/illustration/')||r.url.queryParameters.containsKey('auto_photo')),isEmpty);
          expect(tester.takeException(),isNull);
          await tester.pumpWidget(const SizedBox());await _turn(tester);
        },()=>MockClient((r)async{calls.add(r);
          if(r.url.path=='/v1/feature/${fixture.id(city)}'){final response=Completer<http.Response>();details.add(response);return response.future;}
          if(r.url.path=='/v1/research/quota'){quotas++;if(quotas==1)return quotaReply.future;return _json(_quota());}
          return http.Response('',404);
        }));
        first.dispose();second.dispose();await cities.close();await account.close();
      });
      }
    }
    testWidgets('$city ordinary page without settled gate retains immediate GET and running poll', (tester)async{
      SharedPreferences.setMockInitialValues({'location.city':city,'location.cities':json.encode(_catalog())});
      final cities=await CityCubit.load(),account=await AccountCubit.load();
      final calls=<http.Request>[];String? latest;
      final seed=HouseData(name:_seedName,address:'Точный адрес',cityId:city,featureId:fixture.id(city));
      Widget display(BuildContext _,HouseData house,Widget panel,bool loading,Widget? history){latest=house.name;return Text(house.name);}
      await http.runWithClient(()async{
        await tester.pumpWidget(_app(cities,account,city=='samui'?FeatureHouseLoader(seed:seed,builder:display):MetropolisHouseLoader(seed:seed,builder:display)));
        await _turn(tester);expect(calls,hasLength(1));expect(latest,_cached);
        await tester.pump(const Duration(seconds:3));await _turn(tester);expect(calls,hasLength(2));expect(latest,_resumed);
        expect(calls.every((r)=>r.method=='GET'),isTrue);expect(tester.takeException(),isNull);
        await tester.pumpWidget(const SizedBox());await _turn(tester);
      },()=>MockClient((r)async{if(r.url.path=='/v1/feature/${fixture.id(city)}'){calls.add(r);return _json(_detail(city,calls.length==1?_cached:_resumed,running:calls.length==1));}return http.Response('',404);}));
      await cities.close();await account.close();
    });
  }
  testWidgets('SPb purpose GET/poll freezes hidden, old gate detaches, resumed GET is exact and ordinary page still polls', (tester)async{
    SharedPreferences.setMockInitialValues({'location.city':'spb','location.cities':json.encode(_catalog())});
    final cities=await CityCubit.load(),account=await AccountCubit.load();
    final first=ValueNotifier<bool>(false),second=ValueNotifier<bool>(false);
    final calls=<http.Request>[],pending=Completer<http.Response>();
    String? latest;
    const house=HouseData(name:'Точный дом',address:'Новая улица, 1',purposeUrl:_purposePath);
    Widget build(ValueNotifier<bool>? gate)=>_app(cities,account,_hiddenHolder(gate,HousePurposeLoader(house:house,settledEntry:gate,
      builder:(_,purpose,controls){latest=purpose?.now;return Text(purpose?.now??'Нет назначения');})));
    await http.runWithClient(()async{
      await tester.pumpWidget(build(first));await _turn(tester);expect(calls,isEmpty);
      first.value=true;await _turn(tester);expect(calls,hasLength(1));expect(latest,isNull);
      await tester.pump(const Duration(seconds:3));await _turn(tester);expect(calls,hasLength(2));
      first.value=false;await _turn(tester);pending.complete(_json({'now':_hidden}));
      await _turn(tester);await tester.pump(const Duration(seconds:7));await _turn(tester);
      expect(calls,hasLength(2));expect(latest,isNull);expect(find.text(_hidden,skipOffstage:false),findsNothing);
      await tester.pumpWidget(build(second));await _turn(tester);first.value=true;await _turn(tester);expect(calls,hasLength(2));
      second.value=true;await _turn(tester);expect(calls,hasLength(3));expect(latest,_resumed);
      await tester.pump(const Duration(seconds:7));await _turn(tester);expect(calls,hasLength(3));
      await tester.pumpWidget(const SizedBox());await _turn(tester);
      // Ordinary non-sheet presentation must retain its historical immediate
      // status GET and following poll, even after a sheet was disposed.
      await tester.pumpWidget(build(null));await _turn(tester);expect(calls,hasLength(4));
      await tester.pump(const Duration(seconds:3));await _turn(tester);expect(calls,hasLength(5));expect(latest,_resumed);
      expect(calls.every((r)=>r.method=='GET'&&r.url.path==_purposePath),isTrue);expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());await _turn(tester);
    },()=>MockClient((r)async{if(r.url.path!=_purposePath)return http.Response('',404);calls.add(r);
      if(calls.length==1||calls.length==4)return http.Response('',202);
      if(calls.length==2)return pending.future;return _json({'now':_resumed});}));
    first.dispose();second.dispose();await cities.close();await account.close();
  });
  testWidgets('Samui status-only running reply keeps exact card and caps polling at 100', (tester) async {
    const city='samui';
    SharedPreferences.setMockInitialValues({'location.city':city,'location.cities':jsonEncode(_catalog())});
    final cities=await CityCubit.load(),account=await AccountCubit.load();
    final full=ValueNotifier<bool>(true);
    final seed=HouseData(name:_seedName,address:'Точный адрес',cityId:city,featureId:fixture.id(city));
    var reads=0;String? latest;
    await http.runWithClient(()async{
      await tester.pumpWidget(_app(cities,account,FeatureHouseLoader(seed:seed,settledEntry:full,
        initialDetail:FeatureDetail(_detail(city,_cached,running:true)),
        builder:(_,house,panel,loading,history){latest=house.name;return Text(house.name);})));
      expect(latest,_cached);
      for(var i=0;i<100;i++){await tester.pump(const Duration(seconds:3));await _turn(tester);}
      expect(reads,100);expect(latest,_cached);
      await tester.pump(const Duration(seconds:12));await _turn(tester);expect(reads,100);
      await tester.pumpWidget(const SizedBox());await _turn(tester);expect(tester.takeException(),isNull);
    },()=>MockClient((r)async{
      if(r.url.path=='/v1/feature/${fixture.id(city)}'){
        expect(r.method,'GET');reads++;
        return _json({'city':city,'id':fixture.id(city),'status':'researching','building_status':'researching','research_scope':'building',if(reads.isEven)'info':{}});
      }
      return http.Response('',404);
    }));
    full.dispose();await cities.close();await account.close();
  });

  testWidgets('Moscow stale explicit pilot and status callbacks cannot dispatch while full gate is closed', (tester) async{
    const city='msk';
    SharedPreferences.setMockInitialValues({'location.city':city,'location.cities':jsonEncode(_catalog()),'account.session':'fixture-owner'});
    final cities=await CityCubit.load(),account=await AccountCubit.load(),full=ValueNotifier<bool>(true);
    final calls=<http.Request>[];
    final seed=HouseData(name:_seedName,address:'Точный адрес',cityId:city,featureId:fixture.id(city));
    await http.runWithClient(()async{
      await tester.pumpWidget(_app(cities,account,_hiddenHolder(full,MetropolisHouseLoader(
        seed:seed,settledEntry:full,initialDetail:FeatureDetail(_detail(city,_cached,running:true)),
        builder:(_,house,panel,loading,history)=>SingleChildScrollView(child:panel)))));
      await _turn(tester);
      final stale=tester.widget<MoscowResearchPanel>(find.byType(MoscowResearchPanel));
      full.value=false;await _turn(tester);final boundary=calls.length;
      stale.onStart();stale.onCheck();stale.onQuota();await _turn(tester);
      await tester.pump(const Duration(seconds:7));await _turn(tester);
      expect(calls,hasLength(boundary));expect(calls.every((r)=>r.method=='GET'),isTrue);
      await tester.pumpWidget(const SizedBox());await _turn(tester);expect(tester.takeException(),isNull);
    },()=>MockClient((r)async{calls.add(r);return r.url.path=='/v1/research/quota'?_json(_quota()):http.Response('',404);}));
    full.dispose();await cities.close();await account.close();
  });

}
