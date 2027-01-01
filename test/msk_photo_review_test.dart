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
import 'settings_navigation.dart';
import 'msk_photo_experiment_test.dart' as settings;
import 'owner_expense_settings_test.dart' as expense;

const id = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const other = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
final entry = find.byKey(const ValueKey('owner-photo-review-entry'));
final yes = find.byKey(const ValueKey('photo-review-accept'));
final no = find.byKey(const ValueKey('photo-review-reject'));
final skip = find.byKey(const ValueKey('photo-review-skip'));
final refresh = find.byKey(const ValueKey('photo-review-refresh'));
final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAQAAAADCAIAAAA7ljmRAAAAFElEQVR4nGM8MS2FAQaYGJAACgcAQgoByLO+kjEAAAAASUVORK5CYII=');

Map<String,dynamic> candidate(String target,{String decision='pending',bool preview=false,Object? previewUrl}) {
  final first=target==id,title=first?'File:House front 1.jpg':'File:House front 2.jpg';
  return {
    'candidate_id':target,'city':'msk','building_id':first?'msk-osm-way-1001':'msk-osm-way-1002',
    'address':first?'Тестовая улица, 1':'Тестовая улица, 2',
    'building_point':{'lat':55.75,'lon':37.61},'source_point':{'lat':55.75001,'lon':37.61001},
    'geometry_verified':true,'building_geometry':{'type':'Polygon','coordinates':[[[37.6099,55.7499],[37.6101,55.7499],[37.6101,55.7501],[37.6099,55.7499]]]},
    'source_title':title,'source_page':Uri(scheme:'https',host:'commons.wikimedia.org',pathSegments:['wiki',title.replaceAll(' ','_')]).toString(),
    'priority':'exact_filename_address','identity_state':'exact_unique','license_state':'unverified',
    'source_revision_url':'https://ru.wikivoyage.org/wiki/Special:PermanentLink/776841','source_attribution_license':'CC BY-SA 4.0',
    'preview_allowed':preview,'decision':decision,
    if(preview)'preview_url':previewUrl??'$photoReviewPath/$target/preview',
    if(decision=='rejected')'reason':'wrong_building',
    if(!first)'existing_photo':{'source':'https://commons.wikimedia.org/wiki/File:Existing.jpg','license':'CC BY 4.0'},
  };
}
Map<String,dynamic> queue(List<Map<String,dynamic>> rows,{int offset=0,int limit=20,bool enabled=true,int? firstPending})=>{
  'version':1,'enabled':enabled,'total':rows.length,
  for(final state in ['pending','accepted','rejected','unknown'])state:rows.where((r)=>r['decision']==state).length,
  'category_only_count':3,'offset':offset,
  'next_offset':offset+limit<rows.length?offset+limit:null,
  'first_pending':?firstPending,
  'candidates':rows.skip(offset).take(limit).toList(),
};
Future<void> open(WidgetTester tester,String design,double width,bool dark,String? session)async{
  SharedPreferences.setMockInitialValues({'appearance.design':design,'appearance.animations':false,'appearance.themeMode':dark?'dark':'light','account.session':?session});
  await launch(tester,width:width);
  await tester.tap(find.text('Настройки').last);await tester.pumpAndSettle();
  if (session != null) await openCompactSettingsSection(tester, 'experiments');
}

/// Lets a real picture decode between the frames.
Future<void> settle(WidgetTester tester)async{
  for(var i=0;i<8;i++){
    await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:20)));
    await tester.pump(const Duration(milliseconds:50));
  }
}

void main(){
  test('candidate page binds exact id and source, blocks missing/remote preview and malformed counts',(){
    final raw=candidate(id);
    final blocked=PhotoReviewCandidate.parse(raw);
    expect(blocked.previewAllowed,isFalse);expect(blocked.canReviewAccept,isFalse);
    expect(blocked.pointerRevision?.host,'ru.wikivoyage.org');
    expect(PhotoReviewCandidate.parse({...raw,'source_revision_url':'https://ru.wikivoyage.org/wiki/Special:PermanentLink/776841?token=secret'}).pointerRevision,isNull);
    final item=PhotoReviewCandidate.parse({...raw,'priority':'wikidata_monument_point','source_revision_url':'https://www.wikidata.org/wiki/Q42'});
    expect(item.pointerRevision?.host,'www.wikidata.org');expect(item.priority,'wikidata_monument_point');
    expect(PhotoReviewCandidate.parse({...raw,'source_revision_url':'https://www.wikidata.org/wiki/Special:Search'}).pointerRevision,isNull);
    expect(blocked.geometryVerified,isTrue);expect(blocked.geometry!.id,'msk-osm-way-1001');
    expect(PhotoReviewCandidate.parse(candidate(id,preview:true)).canReviewAccept,isTrue);
    expect(PhotoReviewCandidate.parse(candidate(id,preview:true,previewUrl:'https://commons.wikimedia.org/direct.jpg')).canReviewAccept,isFalse);
    expect(PhotoReviewCandidate.parse(candidate(other,preview:true)).canReviewAccept,isFalse); // prior published photo cannot be replaced
    expect(()=>PhotoReviewCandidate.parse({...raw,'source_page':'https://commons.wikimedia.org/wiki/File:Different.jpg'}),throwsFormatException);
    expect(()=>PhotoReviewCandidate.parse({...raw,'building_id':'msk-osm-way-1001/../bad'}),throwsFormatException);
    expect(()=>PhotoReviewPage.parse({...queue([raw]),'accepted':1},0,20),throwsFormatException);
    final page=PhotoReviewPage.parse(queue([raw,candidate(other)],limit:1),0,1);
    expect(page.nextOffset,1);expect(page.categoryOnlyCount,3);
  });
  test('preview GET is same-origin authenticated, MIME and byte checked, no request without a preview',()async{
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

  test('each decision is allowed only where the server accepts it', () async {
    final requests=<http.Request>[];
    await http.runWithClient(() async {
      Future<void> decide(String action,{String decision='pending',bool preview=true,bool visual=false})=>PhotoReviewRepository.decide('owner',
        PhotoReviewCandidate.parse(candidate(id,preview:preview,decision:decision)),action,visual:visual,reason:action=='reject'?'other':null);
      await expectLater(decide('accept',preview:false,visual:true),throwsFormatException);
      await expectLater(decide('accept'),throwsFormatException);
      await expectLater(decide('accept',decision:'rejected',visual:true),throwsFormatException);
      await expectLater(decide('reject',decision:'rejected'),throwsFormatException);
      await expectLater(decide('skip',decision:'accepted'),throwsFormatException);
      await decide('accept',visual:true);
      await decide('accept',decision:'unknown',visual:true);
      await decide('reject',decision:'accepted');
    },()=>MockClient((request)async{requests.add(request);return expense.jsonResponse({});}));
    expect(requests,hasLength(3));
    expect(json.decode(requests.first.body),{'decision':'accept','confirm':true,'visual_confirmed':true});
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
        expect(find.text('Это этот дом?'),findsOneWidget);
        expect(find.text('File:House front 1.jpg'),findsOneWidget);
        expect(find.byKey(const ValueKey('photo-review-no-preview')),findsOneWidget);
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
      expect(find.textContaining('Проверено 1 из 2'),findsOneWidget);
      expect(find.text('У дома уже есть фото'),findsOneWidget);
      expect(tester.widget<FilledButton>(yes).onPressed,isNull);
      final posts=requests.where((r)=>r.method=='POST').toList();expect(posts,hasLength(1));
      expect(posts.single.url.path,'$photoReviewPath/$id/decision');
      expect(posts.single.headers['X-Steria-Intent']??posts.single.headers['x-steria-intent'],'explicit-review');
      expect(json.decode(posts.single.body),{'decision':'reject','confirm':true,'reason':'wrong_building'});
      await tester.tap(skip);await tester.pumpAndSettle();
      expect(requests.where((r)=>r.method=='POST'),hasLength(2));
      expect(json.decode(requests.where((r)=>r.method=='POST').last.body),{'decision':'skip','confirm':true});
      expect(find.textContaining('Проверено 2 из 2'),findsOneWidget);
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

  testWidgets('the photo is seen first, Yes is one press, the review continues at the first open item',(tester)async{
    final requests=<http.Request>[];final rows=[candidate(other,decision:'rejected'),candidate(id,preview:true)];
    var busy=true;
    await http.runWithClient(()async{
      await open(tester,'glass',390,false,'owner');
      await tester.ensureVisible(entry);await tester.pumpAndSettle();
      await tester.tap(entry);
      for(var i=0;i<10;i++){await tester.pump(const Duration(milliseconds:100));}
      expect(find.text('Тестовая улица, 1'),findsOneWidget); // the second row
      expect(tester.widget<FilledButton>(yes).onPressed,isNull);
      busy=false;
      await tester.tap(find.byKey(const ValueKey('photo-review-retry-preview')));
      await tester.pump();
      await settle(tester);
      expect(find.byKey(const ValueKey('review-preview-$id')),findsOneWidget);
      expect(tester.widget<FilledButton>(yes).onPressed,isNotNull);
      await tester.tap(yes);await tester.pump();
      await settle(tester);
      final posts=requests.where((r)=>r.method=='POST').toList();expect(posts,hasLength(1));
      expect(json.decode(posts.single.body),{'decision':'accept','confirm':true,'visual_confirmed':true});
      expect(find.text('Фото добавлено в карточку дома.'),findsOneWidget);
      expect(tester.widget<FilledButton>(yes).onPressed,isNull);
      expect(tester.widget<OutlinedButton>(no).onPressed,isNotNull); // can be withdrawn
      expect(tester.widget<OutlinedButton>(skip).onPressed,isNull);
      expect(tester.takeException(),isNull);
    },()=>MockClient((request)async{
      requests.add(request);
      if(request.url.path=='/v1/admin/ai-expenses')return settings.expenseResponse(request);
      if(request.url.path==photoReviewPath)return expense.jsonResponse(queue(rows,offset:int.parse(request.url.queryParameters['offset']!),limit:int.parse(request.url.queryParameters['limit']!),firstPending:1));
      if(request.url.path=='$photoReviewPath/$id')return expense.jsonResponse(rows.last);
      if(request.url.path=='$photoReviewPath/$id/preview')return busy?http.Response('',502):http.Response.bytes(png,200,headers:{'content-type':'image/png'});
      if(request.url.path=='$photoReviewPath/$id/decision'){rows[1]=candidate(id,decision:'accepted',preview:true);return expense.jsonResponse({});}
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
