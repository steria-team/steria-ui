import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/account/msk_photo_review.dart';

import 'launch.dart';
import 'msk_photo_experiment_test.dart' as settings;
import 'owner_expense_settings_test.dart' as expense;

const id = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const other = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
final entry = find.byKey(const ValueKey('owner-photo-review-entry'));
final yes = find.byKey(const ValueKey('photo-review-accept'));
final no = find.byKey(const ValueKey('photo-review-reject'));
final skip = find.byKey(const ValueKey('photo-review-skip'));
final refresh = find.byKey(const ValueKey('photo-review-refresh'));
final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lP0AAAAASUVORK5CYII=');

Map<String,dynamic> candidate(String target,{String decision='pending',bool preview=false,Object? license,Object? previewUrl}) {
  final first=target==id,title=first?'File:House front 1.jpg':'File:House front 2.jpg';
  return {
    'candidate_id':target,'city':'msk','building_id':first?'msk-osm-way-1001':'msk-osm-way-1002',
    'address':first?'Тестовая улица, 1':'Тестовая улица, 2',
    'building_point':{'lat':55.75,'lon':37.61},'source_point':{'lat':55.75001,'lon':37.61001},
    'geometry_verified':true,'building_geometry':{'type':'Polygon','coordinates':[[[37.6099,55.7499],[37.6101,55.7499],[37.6101,55.7501],[37.6099,55.7499]]]},
    'source_title':title,'source_page':Uri(scheme:'https',host:'commons.wikimedia.org',pathSegments:['wiki',title.replaceAll(' ','_')]).toString(),
    'priority':'exact_filename_address','identity_state':'exact_unique','license_state':preview?'verified':'unverified',
    'source_revision_url':'https://ru.wikivoyage.org/wiki/Special:PermanentLink/776841','source_attribution_license':'CC BY-SA 4.0',
    'preview_allowed':preview,'decision':decision,
    if(preview)'preview_url':previewUrl??'$photoReviewPath/$target/preview',
    if(preview)'license':license??{'name':'CC BY-SA 4.0','url':'https://creativecommons.org/licenses/by-sa/4.0/','creator':'Fixture author','checked_at':'2026-12-31T07:00:00Z','capture_date':'2015-07-30'},
    if(decision=='rejected')'reason':'wrong_building',
    if(!first)'existing_photo':{'source':'https://commons.wikimedia.org/wiki/File:Existing.jpg','license':'CC BY 4.0'},
  };
}
Map<String,dynamic> queue(List<Map<String,dynamic>> rows,{int offset=0,int limit=20,bool enabled=true})=>{
  'version':1,'enabled':enabled,'total':rows.length,
  for(final state in ['pending','accepted','rejected','unknown'])state:rows.where((r)=>r['decision']==state).length,
  'category_only_count':3,'offset':offset,
  'next_offset':offset+limit<rows.length?offset+limit:null,
  'candidates':rows.skip(offset).take(limit).toList(),
};
Future<void> open(WidgetTester tester,String design,double width,bool dark,String? session)async{
  SharedPreferences.setMockInitialValues({'appearance.design':design,'appearance.animations':false,'appearance.themeMode':dark?'dark':'light','account.session':?session});
  await launch(tester,width:width);
  await tester.tap(find.text('Настройки').last);await tester.pumpAndSettle();
}

void main(){
  test('candidate page binds exact id and source, blocks unverified/remote preview and malformed counts',(){
    final raw=candidate(id);
    final blocked=PhotoReviewCandidate.parse(raw);
    expect(blocked.previewAllowed,isFalse);expect(blocked.canReviewAccept,isFalse);
    expect(blocked.pointerRevision?.host,'ru.wikivoyage.org');
    expect(PhotoReviewCandidate.parse({...raw,'source_revision_url':'https://ru.wikivoyage.org/wiki/Special:PermanentLink/776841?token=secret'}).pointerRevision,isNull);
    expect(blocked.geometryVerified,isTrue);expect(blocked.geometry!.id,'msk-osm-way-1001');
    expect(PhotoReviewCandidate.parse(candidate(id,preview:true)).canReviewAccept,isTrue);
    expect(PhotoReviewCandidate.parse(candidate(id,preview:true,previewUrl:'https://commons.wikimedia.org/direct.jpg')).canReviewAccept,isFalse);
    expect(PhotoReviewCandidate.parse(candidate(id,preview:true,license:{'name':'All rights reserved','url':'https://creativecommons.org/licenses/by-sa/4.0/','creator':'Fixture author','checked_at':'2026-12-31T07:00:00Z'})).canReviewAccept,isFalse);
    expect(PhotoReviewCandidate.parse(candidate(other,preview:true)).canReviewAccept,isFalse); // prior published photo cannot be replaced
    expect(()=>PhotoReviewCandidate.parse({...raw,'source_page':'https://commons.wikimedia.org/wiki/File:Different.jpg'}),throwsFormatException);
    expect(()=>PhotoReviewCandidate.parse({...raw,'building_id':'msk-osm-way-1001/../bad'}),throwsFormatException);
    expect(()=>PhotoReviewPage.parse({...queue([raw]),'accepted':1},0,20),throwsFormatException);
    final page=PhotoReviewPage.parse(queue([raw,candidate(other)],limit:1),0,1);
    expect(page.nextOffset,1);expect(page.categoryOnlyCount,3);
  });
  test('preview GET is same-origin authenticated, MIME and byte checked, no request when unverified',()async{
    final requests=<http.Request>[];
    await http.runWithClient(()async{
      expect(await PhotoReviewRepository.preview('owner',PhotoReviewCandidate.parse(candidate(id))),isNull);
      expect(await PhotoReviewRepository.preview('owner',PhotoReviewCandidate.parse(candidate(id,preview:true))),png);
      expect(await PhotoReviewRepository.preview('owner',PhotoReviewCandidate.parse(candidate(other,preview:true))),isNull); // unsafe MIME mock
    },()=>MockClient((request)async{
      requests.add(request);expect(request.method,'GET');expect(request.headers['Authorization']??request.headers['authorization'],'Bearer owner');
      expect(request.followRedirects,isFalse);
      return http.Response.bytes(png,200,headers:{'content-type':request.url.path.contains(id)?'image/png':'text/html'});
    }));
    expect(requests.map((r)=>r.url.path),['$photoReviewPath/$id/preview','$photoReviewPath/$other/preview']);
  });

  test('future accept is impossible without exact verified metadata and both explicit confirmations', () async {
    final requests=<http.Request>[];
    await http.runWithClient(() async {
      await expectLater(PhotoReviewRepository.decide('owner',PhotoReviewCandidate.parse(candidate(id)), 'accept',visual:true,rights:true), throwsFormatException);
      final verified=PhotoReviewCandidate.parse(candidate(id,preview:true));
      await expectLater(PhotoReviewRepository.decide('owner',verified,'accept',visual:true),throwsFormatException);
      await PhotoReviewRepository.decide('owner',verified,'accept',visual:true,rights:true);
    },()=>MockClient((request)async{requests.add(request);return expense.jsonResponse({});}));
    expect(requests,hasLength(1));
    expect(requests.single.url.path,'$photoReviewPath/$id/decision');
    expect(json.decode(requests.single.body),{'decision':'accept','confirm':true,'visual_confirmed':true,'rights_confirmed':true});
  });

  for(final (design,width,dark) in [('glass',320.0,true),('glass',390.0,false),('classic',320.0,false),('classic',390.0,true)]){
    testWidgets('$design $width dark=$dark owner queue shows exact building, blocked preview, no fake yes or automatic writes',(tester)async{
      final requests=<http.Request>[];final rows=[candidate(id),candidate(other)];
      await http.runWithClient(()async{
        await open(tester,design,width,dark,'owner');
        expect(requests.where((r)=>r.url.path.endsWith('/preview')),isEmpty);
        expect(requests.where((r)=>r.method=='POST'),isEmpty);
        await settings.tapVisible(tester,entry);
        expect(find.text('Тестовая улица, 1'),findsOneWidget);
        expect(find.text('msk-osm-way-1001'),findsOneWidget);
        expect(find.text('File:House front 1.jpg'),findsOneWidget);
        expect(find.textContaining('Это лицензия списка, не снимка.'),findsOneWidget);
        expect(find.byKey(const ValueKey('photo-review-blocked-preview')),findsOneWidget);
        expect(find.textContaining('Категорий без конкретного файла: 3'),findsOneWidget);
        expect(tester.widget<FilledButton>(yes).onPressed,isNull);
        expect(tester.widget<OutlinedButton>(no).onPressed,isNotNull);
        expect(tester.widget<OutlinedButton>(skip).onPressed,isNotNull);
        expect(no.hitTestable(),findsOneWidget);
        expect(skip.hitTestable(),findsOneWidget);
        expect(requests.where((r)=>r.method=='POST'||r.url.path.endsWith('/preview')),isEmpty);
        expect(tester.takeException(),isNull);
        final account=tester.element(yes).read<AccountCubit>();await account.signOut();await tester.pumpAndSettle();
        expect(find.text('Тестовая улица, 1'),findsNothing);expect(find.text('Доступ закрыт.'),findsOneWidget);
      },()=>MockClient((request)async{
        requests.add(request);
        if(request.url.path=='/v1/admin/ai-expenses')return settings.expenseResponse(request);
        if(request.url.path==photoReviewPath)return expense.jsonResponse(queue(rows,offset:int.parse(request.url.queryParameters['offset']!),limit:int.parse(request.url.queryParameters['limit']!)));
        if(request.url.path=='$photoReviewPath/$id')return expense.jsonResponse(rows.first);
        return http.Response('',404);
      }));
    });
  }

  testWidgets('explicit No with reason then Skip: one exact decision each, next exact item, published photo preserved',(tester)async{
    final requests=<http.Request>[];final rows=[candidate(id),candidate(other)];
    await http.runWithClient(()async{
      await open(tester,'glass',320,true,'owner');await settings.tapVisible(tester,entry);
      await tester.tap(no);await tester.pumpAndSettle();
      expect(find.text('Почему нет?'),findsOneWidget);
      await tester.tap(find.text('Отмена'));await tester.pumpAndSettle();
      expect(requests.where((r)=>r.method=='POST'),isEmpty);
      await tester.tap(no);await tester.pumpAndSettle();await tester.tap(find.text('Другой дом'));await tester.pumpAndSettle();
      expect(find.text('Тестовая улица, 2'),findsOneWidget);
      expect(Focus.of(tester.element(find.text('Тестовая улица, 2'))).hasFocus,isTrue);
      expect(tester.widget<Semantics>(find.byKey(const ValueKey('photo-review-notice'))).properties.liveRegion,isTrue);
      expect(skip.hitTestable(),findsOneWidget);
      expect(find.textContaining('Решений: 1 из 2'),findsOneWidget);
      expect(find.text('Прежнее опубликованное фото'),findsOneWidget);
      expect(tester.widget<FilledButton>(yes).onPressed,isNull);
      final posts=requests.where((r)=>r.method=='POST').toList();expect(posts,hasLength(1));
      expect(posts.single.url.path,'$photoReviewPath/$id/decision');
      expect(posts.single.headers['X-Steria-Intent']??posts.single.headers['x-steria-intent'],'explicit-review');
      expect(json.decode(posts.single.body),{'decision':'reject','confirm':true,'reason':'wrong_building'});
      await tester.tap(skip);await tester.pumpAndSettle();
      expect(requests.where((r)=>r.method=='POST'),hasLength(2));
      expect(json.decode(requests.where((r)=>r.method=='POST').last.body),{'decision':'skip','confirm':true});
      expect(find.textContaining('Решений: 2 из 2'),findsOneWidget);
      expect(tester.widget<FilledButton>(yes).onPressed,isNull);
      expect(tester.takeException(),isNull);
    },()=>MockClient((request)async{
      requests.add(request);
      if(request.url.path=='/v1/admin/ai-expenses')return settings.expenseResponse(request);
      if(request.url.path==photoReviewPath)return expense.jsonResponse(queue(rows,offset:int.parse(request.url.queryParameters['offset']!),limit:int.parse(request.url.queryParameters['limit']!)));
      if(request.url.path=='$photoReviewPath/$id')return expense.jsonResponse(rows.first);
      if(request.url.path=='$photoReviewPath/$other')return expense.jsonResponse(rows.last);
      if(request.url.path=='$photoReviewPath/$id/decision'&&request.method=='POST'){rows[0]=candidate(id,decision:'rejected');return expense.jsonResponse({});}
      if(request.url.path=='$photoReviewPath/$other/decision'&&request.method=='POST'){rows[1]=candidate(other,decision:'unknown');return expense.jsonResponse({});}
      return http.Response('',404);
    }));
  });

  testWidgets('lost decision blocks a repeat and refresh is read-only until exact observed outcome',(tester)async{
    final requests=<http.Request>[];final rows=[candidate(id)];
    await http.runWithClient(()async{
      await open(tester,'classic',320,false,'owner');await settings.tapVisible(tester,entry);
      await tester.tap(skip);await tester.pumpAndSettle();
      expect(requests.where((r)=>r.method=='POST'),hasLength(1));
      expect(tester.widget<OutlinedButton>(skip).onPressed,isNull);
      expect(tester.widget<OutlinedButton>(no).onPressed,isNull);
      expect((await SharedPreferences.getInstance()).getString(mskPhotoReviewPendingKey),id);
      await tester.tap(refresh);await tester.pumpAndSettle();
      expect(requests.where((r)=>r.method=='POST'),hasLength(1));
      expect(tester.widget<OutlinedButton>(skip).onPressed,isNull);
      rows[0]=candidate(id,decision:'unknown');await tester.tap(refresh);await tester.pumpAndSettle();
      expect((await SharedPreferences.getInstance()).getString(mskPhotoReviewPendingKey),isNull);
      expect(tester.widget<OutlinedButton>(skip).onPressed,isNull);
    },()=>MockClient((request)async{
      requests.add(request);
      if(request.url.path=='/v1/admin/ai-expenses')return settings.expenseResponse(request);
      if(request.url.path==photoReviewPath)return expense.jsonResponse(queue(rows,offset:int.parse(request.url.queryParameters['offset']!),limit:int.parse(request.url.queryParameters['limit']!)));
      if(request.url.path=='$photoReviewPath/$id')return expense.jsonResponse(rows.first);
      if(request.url.path=='$photoReviewPath/$id/decision')throw http.ClientException('unknown');
      return http.Response('',404);
    }));
  });

  for(final session in <String?>[null,'visitor','owner']){
    testWidgets('review entry hidden for guest/non-owner/403 even after expense owner, $session',(tester)async{
      final requests=<http.Request>[];
      await http.runWithClient(()async{
        await open(tester,'glass',320,true,session);
        expect(entry,findsNothing);expect(requests.where((r)=>r.method=='POST'),isEmpty);
        if(session!='owner')expect(requests.where((r)=>r.url.path.startsWith(photoReviewPath)),isEmpty);
        else expect(requests.where((r)=>r.url.path==photoReviewPath),isNotEmpty);
      },()=>MockClient((request)async{
        requests.add(request);
        if(request.url.path=='/v1/admin/ai-expenses'&&session=='owner')return settings.expenseResponse(request);
        return http.Response('',403);
      }));
    });
  }
}
