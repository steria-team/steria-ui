import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as raw;
import 'package:steriaf/api/owner_backend_image.dart';
import 'package:steriaf/api/owner_http.dart' as owner;
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/house/house_data.dart' show legacyBuildingId;
import 'package:steriaf/ui/widgets/house_image.dart';

class RecordingClient extends raw.BaseClient {
  RecordingClient(this.reply, this.requests);

  final Future<raw.StreamedResponse> Function(raw.BaseRequest) reply;
  final List<raw.BaseRequest> requests;
  bool closed = false;

  @override
  Future<raw.StreamedResponse> send(raw.BaseRequest request) {
    requests.add(request);
    return reply(request);
  }

  @override
  void close() => closed = true;
}

raw.StreamedResponse answer(int status, {Map<String, String> headers = const {}}) =>
    raw.StreamedResponse(Stream.value(utf8.encode('{}')), status, headers: headers);

void main() {
  final base = Uri.parse(HouseRepository.baseUrl);
  late owner.OwnerAccessTransport policy;
  late String? session;
  late int denials;
  late List<raw.BaseRequest> requests;

  setUp(() {
    session = 'current-owner-test';
    denials = 0;
    requests = [];
    policy = owner.OwnerAccessTransport(
      origin: base,
      currentSession: () => session,
      onDenied: () => denials++,
    );
    owner.OwnerAccessTransport.active = policy;
  });

  tearDown(() {
    policy.revoke();
    owner.OwnerAccessTransport.active = null;
  });

  test('no private data before verified owner, exact origin and no query credential or redirect', () async {
    await raw.runWithClient(() async {
      final private = base.resolve('/v1/city/houses?city=msk');
      await expectLater(owner.get(private), throwsA(isA<raw.ClientException>()));
      expect(requests, isEmpty);
      await owner.get(base.resolve('/v1/auth'));
      expect(requests.single.headers.containsKey('Authorization'), isFalse);
      await owner.get(base.resolve('/v1/auth/owner'),
          headers: {'Authorization': 'Bearer $session'});
      expect(requests.last.headers['Authorization'], 'Bearer $session');
      expect(policy.confirmVerifiedOwner(session!), isTrue);
      await owner.get(private);
      expect(requests.last.headers['Authorization'], 'Bearer $session');
      expect(requests.last.followRedirects, isFalse);
      await owner.post(base.resolve('/v1/building-research/msk-osm-way-42'),
          headers: {'X-Steria-Intent': 'explicit-search'});
      expect(requests.last.headers['Authorization'], 'Bearer $session');
      expect(requests.last.headers['X-Steria-Intent'], 'explicit-search');
      final count = requests.length;
      for (final url in [
        Uri.parse('https://example.com/v1/photo/id'),
        base.resolve('/v1/photo/id?session=private'),
        base.resolve('/v1/photo/id?access_token=private'),
      ]) {
        await expectLater(owner.get(url), throwsA(isA<raw.ClientException>()));
      }
      await expectLater(owner.get(private, headers: {'Authorization': 'Bearer stale'}),
          throwsA(isA<raw.ClientException>()));
      expect(requests, hasLength(count));
      session = null;
      await expectLater(owner.get(private), throwsA(isA<raw.ClientException>()));
      expect(requests, hasLength(count));
    }, () => RecordingClient((_) async => answer(200), requests));
  });

  test('public capability is boolean true only from successful auth bootstrap', () async {
    var advertised = <String,dynamic>{'providers':['yandex']};
    var status = 200;
    await raw.runWithClient(() async {
      final repository = AccountRepository();
      for (final value in [null,false,'true',1,true]) {
        advertised = {'providers':['yandex'],if(value!=null)'public_read_only':value};
        expect((await repository.access()).publicReadOnly,value==true);
      }
      expect(await repository.providers(),[SignInProvider.yandex]);
      status=503;
      await expectLater(repository.access(),throwsException);
      expect(policy.canRead,isFalse);
    },()=>RecordingClient((_) async=>raw.StreamedResponse(Stream.value(utf8.encode(json.encode(advertised))),status),requests));
  });

  test('blocked persistent storage preserves guest scope without any owner catalogue', () async {
    final cities=await CityCubit.load(publicScope:true,loadPreferences:() async {
      throw StateError('storage unavailable');
    });
    expect(cities.publicScope,isTrue);
    expect(cities.cities.map((c)=>c.id),['spb']);
    expect(cities.hiddenTreasures,isFalse);
    expect(cities.feedCache('spb'),isNull);
    await cities.close();
  });

  test('guest requires explicit permission and only exact stored GET/HEAD routes, no bearer or write', () async {
    await raw.runWithClient(() async {
      expect(policy.confirmPublicRead(true), isFalse); // stored unverified token
      session = null;
      expect(policy.confirmPublicRead(false), isFalse);
      expect(owner.publicGuest, isFalse);
      expect(owner.ownerActionsAllowed, isFalse);
      expect(policy.confirmPublicRead(true), isTrue);
      expect(owner.publicGuest, isTrue);
      expect(policy.isOpen, isFalse);
      final epoch = policy.generation;
      final allowed = [
        '/v1/cities', '/v1/city/houses?city=msk', '/v1/map/features?city=msk',
        '/v1/osm/search?city=msk&q=x', '/v1/feature/msk-osm-way-42/osm',
        '/v1/feature/msk-osm-way-42', '/v1/building-research/msk-osm-way-42',
        '/v1/house?city=spb&address=x', '/v1/house/id/0123456789abcdef',
        '/v1/house/nearby', '/v1/architect', '/v1/suggest', '/v1/architect/biography',
        '/v1/purpose/42', '/v1/photo/42', '/v1/illustration/42',
        '/v1/illustration/42/beta', '/v1/illustration/42/approximate',
      ];
      for (final path in allowed) {
        expect((await owner.get(base.resolve(path))).statusCode, 200);
        final client = owner.Client();
        expect((await client.head(base.resolve(path))).statusCode, 200);
        client.close();
      }
      final count = requests.length;
      for (final path in [
        ...allowed, '/v1/building-research/msk-osm-way-42/entry',
        '/v1/feature/msk-osm-way-42/research', '/v1/admin/settings', '/',
      ]) {
        await expectLater(owner.post(base.resolve(path)), throwsA(isA<raw.ClientException>()));
      }
      for (final path in [
        '/v1/admin/settings', '/v1/research/quota', '/v1/illustrations/mine',
        '/v1/illustrations/stats', '/v1/feature/42/research/traces',
        '/v1/illustration/42/story', '/v1/illustration/42/beta/story',
        '/v1/illustration/42/geometry-canary', '/v1/photo/42?session_token=private',
        '/v1/photo/a%2Fb', '/v1/photo//42', '/v1/photo/42/',
      ]) {
        await expectLater(owner.get(base.resolve(path)), throwsA(isA<raw.ClientException>()));
      }
      await expectLater(owner.get(base.resolve('/v1/photo/42'), headers: {'Authorization':'Bearer stale'}), throwsA(isA<raw.ClientException>()));
      expect(requests.length, count);
      expect(requests.every((r) => !r.headers.containsKey('Authorization') && !r.followRedirects), isTrue);
      expect(policy.isCurrent(epoch), isTrue);
      final old = owner.Client();
      session = 'new-owner';
      expect(policy.confirmVerifiedOwner(session!), isTrue);
      await expectLater(old.get(base.resolve('/v1/photo/42')), throwsA(isA<raw.ClientException>()));
      old.close();
      expect(owner.ownerActionsAllowed, isTrue);
      expect(owner.publicGuest, isFalse);
    }, () => RecordingClient((_) async => answer(200), requests));
  });

  test('public SPB feed requires exact legacy identity and never substitutes media', () async {
    final id = legacyBuildingId('Fixture address 1', 59.9, 30.3)!;
    final valid = {
      'legacy_id':id,'city_id':'spb','r_name':'Published fixture',
      'r_adress':'Fixture address 1','lat':59.9,'lon':30.3,'r_years_string':'1900',
      'photo':{'url':'/v1/photo/not-this-house','page':'https://commons.wikimedia.org/wiki/File:Fixture.jpg','license':'CC BY 4.0','author':'Fixture'},
      'illustration':'/v1/illustration/not-this-house',
    };
    await raw.runWithClient(() async {
      session = null;
      expect(policy.confirmPublicRead(true), isTrue);
      final page = await CityFeatureRepository().houses('spb',limit:6);
      expect(page.houses.map((h)=>h.legacyId), [id]);
      expect(page.houses.single.year,'1900');
      expect(page.houses.single.photo,isNull);
      expect(page.houses.single.illustration,isNull);
      final accepted = HouseData.fromJson({...valid,
        'photo':{...Map<String,dynamic>.from(valid['photo'] as Map),'url':'/v1/photo/538898dbe2b3d719'},
        'illustration':'/v1/illustration/$id?v=1'},cityId:'spb');
      expect(accepted.photo?.url,'/v1/photo/538898dbe2b3d719');
      expect(accepted.illustration,'/v1/illustration/$id?v=1');
      expect(page.nextOffset,6);
      expect(page.total,7);
      expect(requests.single.url.queryParameters,{'city':'spb','offset':'0','limit':'6'});
      expect(requests.single.headers.containsKey('Authorization'),isFalse);
    }, () => RecordingClient((_) async => raw.StreamedResponse(Stream.value(utf8.encode(json.encode({
      'houses':[valid,{...valid,'legacy_id':'0123456789abcdef'},{...valid,'city_id':'msk'},{...valid,'feature_id':'invalid'}],
      'total':7,'next_offset':6,
    }))),200), requests));
  });

  test('all seven compiled SPB photo IDs are distinct from exact house IDs; only projected canonical media appears', () {
    // Metadata from the immutable seven-entry catalogue; synthetic credits
    // simulate a future approved DTO only, never claim actual rights/bytes.
    const rows = <(String,String,String,double,double)>[
      ('46c21a0ced64be76','9ca942b7b7e9c3c3','190000, г.Санкт-Петербург, Исаакиевская площадь, дом 4, литера А',59.934087,30.306124),
      ('7fd8c1b7e10cc830','538898dbe2b3d719','г.Санкт-Петербург, Невский проспект, дом 28, литера А',59.935859,30.32587),
      ('6e75632ccf52d10a','5af76d38415d25b2','г.Санкт-Петербург, Университетская набережная, дом 3, литера Б',59.94153,30.30425),
      ('3687ee9f01feb47a','27ad6c408e024e1c','191011, г.Санкт-Петербург, набережная канала Грибоедова, дом 2б, литера А',59.940093,30.328824),
      ('ea9997a76d5d3f25','99f0b6886c726f94','197046, г.Санкт-Петербург, Кронверкский проспект, дом 7, литера А',59.955195,30.323899),
      ('7c336ebedd2670a4','48c20e55305841c7','191011, г.Санкт-Петербург, Невский проспект, дом 56, литера А',59.934406,30.338045),
      ('c8fb799958d5ecab','144a08fd3c55276a','г.Санкт-Петербург, Садовая улица, дом 2, литера А',59.940414,30.33767),
    ];
    session=null;expect(policy.confirmPublicRead(true),isTrue);
    for (final (houseId,photoId,address,lat,lon) in rows) {
      final data=<String,dynamic>{'legacy_id':houseId,'city_id':'spb','r_name':'Fixture',
        'r_adress':address,'lat':lat,'lon':lon};
      final photo=<String,dynamic>{'url':'/v1/photo/$photoId','author':'Synthetic fixture',
        'license':'CC BY 4.0','page':'https://commons.wikimedia.org/wiki/File:Fixture.jpg'};
      expect(houseId,isNot(photoId));
      final accepted=HouseData.fromJson({...data,'photo':photo});
      expect(accepted.legacyId,houseId);expect(accepted.photo?.url,'/v1/photo/$photoId');
      expect(accepted.photoReference,isNull);
      expect(HouseData.fromJson(data).photo,isNull); // not projected / revoked
      expect(HouseData.fromJson({...data,'legacy_id':'0000000000000000','photo':photo}).photo,isNull);
      for(final bad in [
        {...photo,'url':'https://evil.invalid/v1/photo/$photoId'},
        {...photo,'url':'/v1/photo/$photoId?session=owner'},
        {...photo,'url':'/v1/photo/invalid'},
        {...photo,'author':''},
        {...photo,'license':''},
        {...photo,'page':'https://evil.invalid/file'},
      ]){expect(HouseData.fromJson({...data,'photo':bad}).photo,isNull);}
    }
  });

  test('a late owner gate denial cannot revoke a newer verified public scope', () async {
    final pending=Completer<raw.StreamedResponse>();
    await raw.runWithClient(() async {
      expect(policy.confirmVerifiedOwner(session!),isTrue);
      final request=owner.get(base.resolve('/v1/photo/old'));
      final rejection=expectLater(request,throwsA(isA<raw.ClientException>()));
      await Future<void>.delayed(Duration.zero);
      session=null;expect(policy.confirmPublicRead(true),isTrue);
      final current=policy.generation;
      pending.complete(answer(401,headers:{'x-steria-owner-gate':'denied'}));
      await rejection;
      expect(policy.isCurrent(current),isTrue);
      expect(policy.isGuest,isTrue);
      expect(denials,0);
    },()=>RecordingClient((_)=>pending.future,requests));
  });

  test('guest stream is revoked at logout or gate denial, with no stale bytes into owner', () async {
    final pending = Completer<raw.StreamedResponse>();
    var hold = true;
    await raw.runWithClient(() async {
      session = null;
      expect(policy.confirmPublicRead(true), isTrue);
      final read = owner.get(base.resolve('/v1/photo/42'));
      final rejection = expectLater(read, throwsA(isA<raw.ClientException>()));
      await Future<void>.delayed(Duration.zero);
      expect(requests, hasLength(1));
      session = 'new-owner';
      expect(policy.confirmVerifiedOwner(session!), isTrue);
      hold = false;
      pending.complete(answer(200));
      await rejection;
      session = null;
      expect(policy.confirmPublicRead(true), isTrue);
      await expectLater(owner.get(base.resolve('/v1/photo/42')), throwsA(isA<raw.ClientException>()));
      expect(denials, 1);
      expect(policy.canRead, isFalse);
    }, () => RecordingClient((_) async => hold ? await pending.future :
      answer(401, headers: {'x-steria-owner-gate':'denied'}), requests));
  });

  test('card entry repository is owner-gated, exact and cannot dispatch with stale session', () async {
    const repository = BuildingResearchRepository();
    const identity = BuildingResearchIdentity('msk', 'msk-osm-way-42');
    await raw.runWithClient(() async {
      await expectLater(repository.read(identity), throwsA(isA<raw.ClientException>()));
      await expectLater(repository.enter(identity), throwsA(isA<raw.ClientException>()));
      expect(requests, isEmpty);
      expect(policy.confirmVerifiedOwner(session!), isTrue);
      await repository.read(identity, session: session);
      await repository.enter(identity, session: session);
      expect(requests.map((r) => r.method), ['GET', 'POST']);
      expect(requests.last.url.path, '/v1/building-research/msk-osm-way-42/entry');
      expect(requests.last.url.queryParameters, {'city': 'msk', 'accuracy': 'balanced'});
      expect(requests.last.headers['X-Steria-Intent'], 'card-open');
      expect(requests.every((r) => r.headers['Authorization'] == 'Bearer $session' &&
          !r.followRedirects), isTrue);
      await expectLater(repository.enter(identity, session: 'stale'), throwsA(isA<raw.ClientException>()));
      policy.revoke();
      await expectLater(repository.enter(identity, session: session), throwsA(isA<raw.ClientException>()));
      expect(requests, hasLength(2));
    }, () => RecordingClient((_) async => raw.StreamedResponse(
        Stream.value(utf8.encode('{"city":"msk","id":"msk-osm-way-42","search_available":false,"status":"not_tried"}')),
        200), requests));
  });

  test('business 403 is distinct; gate denial revokes immediately, and reauth uses a new epoch', () async {
    var status = 403;
    var headers = <String, String>{};
    await raw.runWithClient(() async {
      expect(policy.confirmVerifiedOwner(session!), isTrue);
      final old = policy.generation;
      final uri = base.resolve('/v1/photo/exact');
      expect((await owner.get(uri)).statusCode, 403);
      expect(policy.isCurrent(old), isTrue);
      expect(denials, 0);
      headers = {'x-steria-owner-gate': 'denied'};
      await expectLater(owner.get(uri), throwsA(isA<raw.ClientException>()));
      expect(denials, 1);
      expect(policy.isOpen, isFalse);
      expect(policy.isCurrent(old), isFalse);
      final previous = requests.length;
      await expectLater(owner.get(uri), throwsA(isA<raw.ClientException>()));
      expect(requests, hasLength(previous));
      status = 200;
      headers = {};
      expect(policy.confirmVerifiedOwner(session!), isTrue);
      expect(policy.generation, isNot(old));
      expect((await owner.get(uri)).statusCode, 200);
    }, () => RecordingClient((_) async => answer(status, headers: headers), requests));
  });

  test('in-flight protected response cannot survive sign-out or reopen', () async {
    final pending = Completer<raw.StreamedResponse>();
    final clients = <RecordingClient>[];
    await raw.runWithClient(() async {
      expect(policy.confirmVerifiedOwner(session!), isTrue);
      final read = owner.get(base.resolve('/v1/feature/msk-osm-way-42'));
      final rejection = expectLater(read, throwsA(isA<raw.ClientException>()));
      await Future<void>.delayed(Duration.zero);
      expect(requests, hasLength(1));
      session = null;
      policy.revoke();
      expect(clients.single.closed, isTrue);
      session = 'new-owner-test';
      expect(policy.confirmVerifiedOwner(session!), isTrue);
      pending.complete(answer(200));
      await rejection;
    }, () {
      final client = RecordingClient((_) => pending.future, requests);
      clients.add(client);
      return client;
    });
  });

  testWidgets('guest photo placeholder and exact approved photo are read only without bearer', (tester) async {
    final bytes = base64.decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );
    await raw.runWithClient(() async {
      session=null;
      expect(policy.confirmPublicRead(true),isTrue);
      await tester.pumpWidget(const MaterialApp(home:HouseImage(photo:null)));
      expect(find.text('Фото пока не опубликовано'),findsOneWidget);
      final photo=HousePhoto.fromJson({'url':'/v1/photo/test-exact','author':'Fixture',
        'license':'CC BY 4.0','page':'https://commons.wikimedia.org/wiki/File:Fixture.jpg'});
      final image=houseImage(photo);
      await tester.pumpWidget(MaterialApp(home:HouseImage(photo:photo)));
      await tester.runAsync(() async {await precacheImage(image,tester.element(find.byType(HouseImage)));});
      await tester.pumpAndSettle();
      expect(requests.every((r)=>r.method=='GET'&&!r.headers.containsKey('Authorization')),isTrue);
      expect(requests,isNotEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },()=>RecordingClient((_) async=>raw.StreamedResponse(Stream.value(bytes),200),requests));
  });

  testWidgets('backend image loads authenticated bytes; revoked generation cannot be reused', (tester) async {
    final bytes = base64.decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );
    final photo = HousePhoto.fromJson({
      'url': '/v1/photo/test-exact',
      'author': 'Fixture',
      'license': 'CC BY 4.0',
      'page': 'https://commons.wikimedia.org/wiki/File:Fixture.jpg',
    });
    await raw.runWithClient(() async {
      expect(policy.confirmVerifiedOwner(session!), isTrue);
      final first = houseImage(photo);
      expect(first, isA<OwnerBackendImage>());
      final key = await (first as OwnerBackendImage).obtainKey(ImageConfiguration.empty);
      await tester.pumpWidget(MaterialApp(home: HouseImage(photo: photo)));
      await tester.runAsync(() async {
        await precacheImage(first, tester.element(find.byType(HouseImage)));
      });
      await tester.pumpAndSettle();
      expect(requests, isNotEmpty);
      expect(requests.every((r) =>
          r.url == base.resolve('/v1/photo/test-exact') &&
          r.headers['Authorization'] == 'Bearer $session' &&
          !r.followRedirects), isTrue);
      final count = requests.length;
      session = null;
      policy.revoke();
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      await tester.pumpWidget(MaterialApp(
        key: UniqueKey(),
        home: HouseImage(photo: photo),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Фото не загрузилось'), findsOneWidget);
      expect(requests, hasLength(count));
      session = 'current-owner-test';
      expect(policy.confirmVerifiedOwner(session!), isTrue);
      final next = houseImage(photo) as OwnerBackendImage;
      expect(await next.obtainKey(ImageConfiguration.empty), isNot(key));
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => RecordingClient((_) async =>
        raw.StreamedResponse(Stream.value(Uint8List.fromList(bytes)), 200), requests));
  });
}
