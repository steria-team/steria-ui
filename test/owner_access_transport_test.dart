import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as raw;
import 'package:steriaf/api/owner_backend_image.dart';
import 'package:steriaf/api/owner_http.dart' as owner;
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/house/building_research.dart';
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
