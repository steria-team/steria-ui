import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/api/owner_http.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/building_reliability.dart';
import 'package:steriaf/ui/widgets/house_image.dart';

import 'owner_access_gate_test.dart' as gate;
import 'metropolises_test.dart' as fixture;
import 'city_photo_parity_test.dart' as photo;

const city='msk';
final id=fixture.id(city);
final media=photo.imageId(city,id);
final png=base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

Map<String,dynamic> source(String value,String confidence,String title)=> {
  'value':value,'confidence':confidence,'verified':confidence=='verified',
  'source':{'title':title,'url':'https://example.org/${title.replaceAll(' ','-')}'},
};
Map<String,dynamic> fact(String value,String confidence,String title)=> {
  'value':value,'confidence':confidence,'sources':[source(value,confidence,title)],
};
final facts=<String,dynamic>{
  'name':fact('Exact building','source_reported','Identity register'),
  'address':fact('Exact address 1','map_derived','Map source'),
  'years':fact('1902','verified','Verified year archive'),
  'style':fact('Reported style','source_reported','Reported style source'),
  'purpose':fact('AI purpose','ai_found','AI purpose source'),
  'architect':{'confidence':'conflict','conflict':true,'sources':[
    source('Architect A','verified','Verified architect A'),
    source('Architect B','verified','Verified architect B'),
    source('Unverified architect','ai_found','Hidden architect source'),
  ]},
  'floors':fact('5','source_reported','Registry floors source'),
  'opened':fact('2006','source_reported','Mall catalogue source'),
  'series':{'value':'Verified series','confidence':'verified','conflict':true,'sources':[
    source('Verified series','verified','Verified series source'),
    source('Other series','source_reported','Unverified series source'),
  ]},
};
final strictFacts=<String,dynamic>{
  'name':facts['name'],'address':facts['address'],'years':facts['years'],
  'style':{'confidence':'unknown','sources':[]},'purpose':{'confidence':'unknown','sources':[]},
  'architect':{'confidence':'conflict','conflict':true,'sources':[
    source('Architect A','verified','Verified architect A'),
    source('Architect B','verified','Verified architect B'),
  ]},
  'floors':{'confidence':'unknown','sources':[]},'series':fact('Verified series','verified','Verified series source'),
};
Map<String,dynamic> house()=> {
  ...photo.house(city,photo:true),
  'building_facts':facts,
  'photo':{
    'url':'/v1/photo/$media','page':'https://commons.wikimedia.org/wiki/File:Fixture.jpg',
    'author':'Fixture photographer','license':'CC BY-SA 4.0',
    'license_url':'https://creativecommons.org/licenses/by-sa/4.0/',
  },
}..remove('illustration')..remove('illustration_beta')..remove('purpose_url');

void main(){
  tearDown(()=>OwnerAccessTransport.active=null);
  testWidgets('guest Samui exact card shows separately attributed site only when expanded',(tester)async{
    SharedPreferences.setMockInitialValues({
      'appearance.design':'glass','appearance.animations':false,'location.city':'samui',
      'location.research_accuracy':'expanded','account.session':'guest-test',
    });
    final requests=<http.Request>[];
    final sid=fixture.id('samui');
    final address=gate.publicSite.replace(queryParameters:{'city':'samui','building':sid});
    await http.runWithClient(()async{
      final (account,policy)=await gate.mount(tester,address:address,design:'glass');
      await tester.pumpAndSettle();
      expect(policy.isGuest,isTrue);
      expect(find.byType(BuildingCardFacts),findsOneWidget);
      final site=find.text('Fixture public place');
      await tester.ensureVisible(site);await tester.pumpAndSettle();
      expect(site,findsOneWidget);
      expect(find.text('Организация в здании'),findsOneWidget);
      expect(find.text('Fixture public cafe'),findsOneWidget);
      expect(find.text('1777'),findsNothing);
      final detailReads=requests.where((r)=>r.url.path=='/v1/feature/$sid').length;
      expect(detailReads,greaterThan(0));
      final cubit=tester.element(find.byType(BuildingCardFacts)).read<CityCubit>();
      await cubit.setResearchAccuracy(ResearchAccuracy.strict);await tester.pumpAndSettle();
      expect(site,findsNothing);expect(find.text('Fixture public cafe'),findsNothing);
      expect(requests.every((r)=>r.method=='GET'),isTrue);
      expect(requests.where((r)=>r.url.path=='/v1/feature/$sid').length,detailReads);
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox.shrink());await tester.pumpAndSettle();await account.close();
    },()=>MockClient((r)async{
      requests.add(r);
      if(r.url.path=='/v1/auth')return fixture.jsonResponse({'providers':['yandex'],'guest_read_only':true});
      if(r.url.path=='/v1/auth/owner')return http.Response('{}',403);
      if(r.url.path=='/v1/cities')return fixture.jsonResponse(fixture.catalog());
      if(r.url.path=='/v1/city/houses')return fixture.jsonResponse({'houses':[],'total':0});
      if(r.url.path=='/v1/feature/$sid')return fixture.jsonResponse(fixture.detail('samui'));
      if(r.url.path=='/v1/building-research/$sid')return fixture.jsonResponse({'city':'samui','id':sid,'status':'partial',
        'reason':'public_read_only','building_facts':{},'filtered_fields':[],'missing_fields':[]});
      return http.Response('',404);
    }));
  });
  for(final design in ['glass','classic']){
    for(final owner in [true,false]){
      testWidgets('$design ${owner?'owner':'guest'} same stored strict/expanded facts, exact sources and no new provider work',(tester)async{
        SharedPreferences.setMockInitialValues({
          'appearance.design':design,'appearance.animations':false,
          'appearance.themeMode':design=='glass'?'light':'dark',
          'location.city':city,'location.research_accuracy':'expanded',
          'account.session':owner?'fixture-owner':'fixture-guest',
        });
        final requests=<http.Request>[];
        final held=Completer<http.Response>();
        await http.runWithClient(()async{
          final (account,policy)=await gate.mount(tester,address:gate.exact,design:design);
          await tester.pump(const Duration(milliseconds:200));
          final image=HouseData.fromJson(house(),cityId:city).photo!;
          final cardFinder=find.byType(BuildingCardFacts);
          for(var i=0;i<8&&cardFinder.evaluate().isEmpty;i++)await tester.pump(const Duration(milliseconds:50));
          expect(cardFinder,findsOneWidget);
          await tester.runAsync(()async{
            await precacheImage(houseImage(image),tester.element(cardFinder));
          });
          await tester.pumpAndSettle();
          expect(policy.isOpen,owner);expect(policy.isGuest,!owner);
          final cubit=tester.element(cardFinder).read<CityCubit>();
          BuildingCardFacts card()=>tester.widget<BuildingCardFacts>(cardFinder);
          BuildingReliabilitySummary summary()=>tester.widget<BuildingReliabilitySummary>(find.byType(BuildingReliabilitySummary));
          ReliabilityField field(String name)=>summary().fields.singleWhere((f)=>f.field==name);
          void expanded(){
            expect(card().house.year,'1902');
            expect(card().house.style,'Reported style');
            expect(card().house.purpose?.now,'AI purpose');
            expect(card().house.accuracy('floors')?.value,'5');
            expect(card().house.accuracy('opened')?.value,'2006');
            expect(card().house.accuracy('series')?.value,'Verified series');
            expect(field('style').fact.sources.single.title,'Reported style source');
            expect(field('purpose').fact.sources.single.title,'AI purpose source');
            expect(field('architect').fact.sources.map((s)=>s.title),
              containsAll(['Verified architect A','Verified architect B','Hidden architect source']));
            expect(field('architect').fact.conflict,isTrue);
            expect(summary().photo?.author,'Fixture photographer');
            expect(summary().photo?.page.toString(),image.page.toString());
          }
          void strict(){
            expect(card().house.year,'1902');
            expect(card().house.style,isNull);
            expect(card().house.purpose?.now,isEmpty);
            expect(card().house.accuracy('floors')?.value,isNull);
            expect(card().house.accuracy('opened')?.value,isNull);
            expect(find.text('Торговый центр открыт'),findsNothing);
            expect(card().house.accuracy('series')?.value,'Verified series');
            expect(field('style').fact.sources,isEmpty);
            expect(field('purpose').fact.sources,isEmpty);
            expect(field('architect').fact.sources.map((s)=>s.title),
              unorderedEquals(['Verified architect A','Verified architect B']));
            expect(field('architect').fact.conflict,isTrue);
            expect(field('floors').filtered,isTrue);
            expect(field('series').fact.value,'Verified series');
            expect(field('series').fact.sources.single.title,'Verified series source');
            expect(field('series').filtered,isTrue);
            expect(card().house.name,'Exact building');
            expect(card().house.address,'Exact address 1');
            expect(summary().photo?.author,'Fixture photographer');
          }
          expanded();
          final cat=find.byKey(const ValueKey('building-reliability-summary'));
          await tester.ensureVisible(cat);await tester.pumpAndSettle();
          final before=requests.length;
          await tester.tap(cat);await tester.pumpAndSettle();
          expect(find.text('Точность сведений: Расширенная'),findsOneWidget);
          expect(find.byKey(const ValueKey('reliability-field-style')),findsOneWidget);
          await tester.ensureVisible(find.byKey(const ValueKey('reliability-field-style')));
          await tester.pumpAndSettle();
          expect(find.text('Reported style source'),findsWidgets);
          await tester.tap(find.byKey(const ValueKey('reliability-field-style')));await tester.pumpAndSettle();
          expect(find.text('Область: здание, не организация внутри него.'),findsOneWidget);
          expect(find.text('Reported style source'),findsWidgets);
          Navigator.of(tester.element(find.text('Область: здание, не организация внутри него.'))).pop();
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.byKey(const ValueKey('reliability-photo')));await tester.pumpAndSettle();
          expect(find.textContaining('Fixture photographer'),findsWidgets);
          expect(find.byKey(const ValueKey('photo-license-link')),findsWidgets);
          Navigator.of(tester.element(find.byKey(const ValueKey('reliability-photo')))).pop();
          await tester.pumpAndSettle();
          expect(requests.length,before,reason:'cat and source disclosure must be local');
          await cubit.setResearchAccuracy(ResearchAccuracy.strict);
          await tester.pump();await tester.pump(const Duration(milliseconds:50));
          // A held/old strict response cannot briefly reveal expanded values.
          strict();
          held.complete(fixture.jsonResponse({
            'city':city,'id':id,'requested_id':id,'accuracy':'strict','status':'partial',
            'search_available':false,'reason':'public_read_only','building_facts':strictFacts,
            'filtered_fields':['style','purpose','floors'],'missing_fields':['style','purpose'],
          }));
          await tester.pumpAndSettle();strict();
          await tester.ensureVisible(cat);await tester.pumpAndSettle();
          final strictBefore=requests.length;
          await tester.tap(cat);await tester.pumpAndSettle();
          expect(find.text('Точность сведений: Строгая'),findsOneWidget);
          expect(find.text('Reported style source'),findsNothing);
          expect(find.text('AI purpose source'),findsNothing);
          expect(find.text('Hidden architect source'),findsNothing);
          expect(find.text('Unverified series source'),findsNothing);
          expect(find.text('Часть сведений скрыта выбранной точностью'),findsWidgets);
          final architect=find.byKey(const ValueKey('reliability-field-architect'));
          await tester.ensureVisible(architect);await tester.pumpAndSettle();await tester.tap(architect);await tester.pumpAndSettle();
          expect(find.text('Verified architect A'),findsWidgets);
          expect(find.text('Verified architect B'),findsWidgets);
          expect(find.text('Hidden architect source'),findsNothing);
          Navigator.of(tester.element(find.text('Область: здание, не организация внутри него.'))).pop();
          await tester.pumpAndSettle();
          Navigator.of(tester.element(find.text('Точность сведений: Строгая'))).pop();
          await tester.pumpAndSettle();
          expect(requests.length,strictBefore);
          await cubit.setResearchAccuracy(ResearchAccuracy.expanded);await tester.pumpAndSettle();expanded();
          expect(requests.every((r)=>r.method=='GET'),isTrue);
          final modeRequests=requests.where((r)=>r.url.path=='/v1/building-research/$id').map((r)=>r.url.queryParameters['accuracy']).toList();
          expect(modeRequests,containsAllInOrder(['expanded','strict','expanded']));
          expect(requests.where((r)=>r.url.path.contains('/research/traces')||r.url.path.startsWith('/v1/admin/')).every((r)=>owner),isTrue);
          expect(requests.every((r)=>r.url.host==Uri.parse(HouseRepository.baseUrl).host),isTrue);
          expect(tester.takeException(),isNull);
          await tester.pumpWidget(const SizedBox.shrink());await tester.pumpAndSettle();await account.close();
        },()=>MockClient((r) async{
          requests.add(r);
          if(r.url.path=='/v1/auth')return fixture.jsonResponse({'providers':['yandex'],'guest_read_only':true});
          if(r.url.path=='/v1/auth/owner')return owner?fixture.jsonResponse({'owner':true}):http.Response('{}',403);
          if(r.url.path=='/v1/cities')return fixture.jsonResponse({'cities':[
            for(final c in fixture.catalog()['cities']){...c as Map,if(owner)'building_research_enabled':true},
          ]});
          if(r.url.path=='/v1/city/houses')return fixture.jsonResponse({'houses':[],'total':0});
          if(r.url.path=='/v1/feature/$id')return fixture.jsonResponse({...fixture.detail(city),'house':house(),'status':'known','photo_status':'ready'});
          if(r.url.path=='/v1/photo/$media')return http.Response.bytes(png,200);
          if(r.url.path=='/v1/building-research/$id'){
            if(r.url.queryParameters['accuracy']=='strict')return held.future;
            return fixture.jsonResponse({'city':city,'id':id,'requested_id':id,'accuracy':'expanded','status':'partial',
              'search_available':false,'reason':'public_read_only','building_facts':facts,
              'filtered_fields':[],'missing_fields':[]});
          }
          return http.Response('',404);
        }));
      },timeout:const Timeout(Duration(seconds:45)));
    }
  }
}
