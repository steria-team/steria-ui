import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:steriaf/api/owner_http.dart' show OwnerAccessTransport;
import 'package:steriaf/bloc/birds/birds.dart';
import 'package:steriaf/bloc/house/house_repository.dart';

const _asset = {
  'url': 'https://bucket.example.org/image?expires=1&signature=a%2Bb',
  'thumbnail_url': 'https://bucket.example.org/thumb',
  'author': 'Автор',
  'license': 'CC BY',
  'source': 'iNaturalist',
  'license_url': 'https://creativecommons.org/licenses/by/4.0/',
  'source_url': 'https://www.inaturalist.org/photos/123',
  'duration': 12,
  'type': 'photo',
  'quality': 'A',
};
const _king = {
  'code': 'comkin1',
  'name': 'Обыкновенный зимородок',
  'scientific': 'Alcedo atthis',
  'english': 'Common Kingfisher',
  'name_source': 'ebird',
};
const _lake = {
  'id': 'L123',
  'name': 'Чавенг',
  'lat': 9.54,
  'lng': 100.04,
  'distance_km': 2.5,
  'top_species': 'comkin1',
  'species_count': 86,
};
http.Response _reply(Object value, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(value)), status);
void main() {
  final api = BirdApi();
  setUp(() {
    BirdApi.enabledChanges.value = null;
    final gate = OwnerAccessTransport(
      origin: Uri.parse(HouseRepository.baseUrl),
      currentSession: () => 'test-session',
      onDenied: () {},
    );
    gate.confirmVerifiedOwner('test-session');
    OwnerAccessTransport.active = gate;
  });
  tearDown(() {
    OwnerAccessTransport.active?.revoke();
    OwnerAccessTransport.active = null;
    BirdApi.enabledChanges.value = null;
  });

  test('Thai wall clock around midnight, offset and unknown dates', () {
    for (final value in [
      '2027-01-01T17:05:00Z',
      '2027-01-02T00:05:00+07:00',
      '2027-01-02 00:05',
    ]) {
      expect(birdDate(value), DateTime.utc(2027, 1, 2, 0, 5));
    }
    expect(birdDate('2027-01-02'), DateTime.utc(2027, 1, 2));
    for (final value in [null, '', 'invalid', true]) {
      expect(birdDate(value), isNull);
    }
  });
  test(
    'licensed HTTPS media, max five, thumbnail fallback and localization',
    () {
      final bird = BirdSpecies.fromJson({
        ..._king,
        'photos': [
          null,
          'bad',
          for (final entry in [
            {'url': 'http://unsafe.org'},
            {'source_url': 'https://user@host/'},
            {'license': ''},
            {'license': '©'},
            {'author': ''},
            {'license_url': 'data:text/plain,X'},
          ])
            {..._asset, ...entry},
          ...List.filled(7, _asset),
        ],
        'recordings': [
          {
            ..._asset,
            'thumbnail_url': '',
            'type': 'song',
            'source': 'xeno-canto',
            'license': 'CC BY-NC-SA 4.0',
          },
        ],
      });
      expect(bird.photos, hasLength(5));
      expect(
        bird.photos.every(
          (p) =>
              p.author == 'Автор' &&
              p.license == 'CC BY' &&
              p.url == _asset['url'],
        ),
        isTrue,
      );
      expect(bird.photos.first.preview, _asset['thumbnail_url']);
      expect(bird.recordings.single.preview, _asset['url']);
      expect(bird.hasAudio, isTrue);
      expect(bird.translated, isTrue);
      for (final word in ['  ЗИМОро ', 'common', 'atthis']) {
        expect(bird.matches(word), isTrue);
      }
      expect(bird.matches('egret'), isFalse);
      expect(
        BirdSpecies.fromJson({..._king, 'name_source': 'en'}).translated,
        isFalse,
      );
      expect(
        BirdSpecies.fromJson({..._king, 'name_source': 'scientific'})
            .translated,
        isFalse,
      );
    },
  );
  test('drop malformed coordinates, empty catalogue rows and missing IDs', () {
    final d = BirdData.fromJson({
      'species': [{}, null, _king],
      'hotspots': [
        _lake,
        {..._lake, 'lat': 91},
        {..._lake, 'lng': double.nan},
        {..._lake, 'lat': null},
        {..._lake, 'id': ''},
      ],
      'observations': [
        {
          'code': 'comkin1',
          'lat': 9.51,
          'lng': 100.0,
          'observed_at': '2027-01-02',
          'valid': true,
          'notable': true,
        },
        {'code': 'comkin1', 'lat': 0, 'lng': 0},
        {'code': 'comkin1', 'lat': 9, 'lng': -185},
      ],
      'stale': true,
      'updated_at': '2027-01-02',
    });
    expect(d.hotspots.single.distanceKm, 2.5);
    expect(d.species.single.code, 'comkin1');
    expect(d.observations.single.notable, isTrue);
    expect(d.observations.single.valid, isTrue);
    expect(d.updatedAt, d.observations.single.observedAt);
    expect(d.stale, isTrue);
  });
  test('only the Steria owner transport is used for all endpoints', () async {
    final paths = <String>[];
    await http.runWithClient(
      () async {
        expect((await api.settings()).audio, isTrue);
        expect((await api.regions()).single.name, 'Сураттани');
        expect((await api.species('TH-84')).species.single.name, _king['name']);
        expect(
          (await api.detail('comkin1', 'TH-84')).species.single.code,
          'comkin1',
        );
        expect((await api.place('L123')).hotspots.single.speciesCount, 86);
        await api.hotspots('TH-84');
        await api.nearby(9.5, 100.1, 50);
        await api.observations('TH-84', notable: true);
        expect((await api.stats(7)).single['source'], 'ebird');
        expect((await api.setEnabled(false)).enabled, isFalse);
        expect(BirdApi.enabledChanges.value, isFalse);
      },
      () => MockClient((r) async {
        expect(r.url.origin, Uri.parse(HouseRepository.baseUrl).origin);
        expect(r.url.path, startsWith('/v1/birds/'));
        expect(r.headers['Authorization'], 'Bearer test-session');
        expect(r.followRedirects, isFalse);
        paths.add(r.url.toString().split('/v1/birds/').last);
        if (r.method == 'POST') {
          expect(jsonDecode(r.body), {'enabled': false});
          return _reply({'available': true, 'enabled': false});
        }
        return _reply({
          'available': true,
          'enabled': true,
          'audio': true,
          'species': _king,
          'hotspot': _lake,
          'regions': [
            {'code': 'TH-84', 'name': 'Сураттани'},
          ],
          'stats': [
            {'source': 'ebird'},
          ],
        });
      }),
    );
    expect(paths, [
      'settings',
      'regions',
      'species?region=TH-84',
      'species/comkin1?region=TH-84',
      'hotspots/L123',
      'hotspots?region=TH-84',
      'hotspots?lat=9.5&lng=100.1&radius=50',
      'observations?region=TH-84&notable=true',
      'stats?days=7',
      'settings',
    ]);
  });
  test(
    'old server, wrong payload, injection and access revocation fail closed',
    () async {
      var calls = 0;
      await http.runWithClient(
        () async {
          expect((await api.settings()).available, isFalse);
          await expectLater(api.detail('other', 'TH'), throwsFormatException);
          await expectLater(api.place('L999'), throwsFormatException);
          await expectLater(api.detail('../bad', 'TH'), throwsFormatException);
          await expectLater(api.place('bad?x=1'), throwsFormatException);
          await expectLater(api.species('TH'), throwsStateError);
          OwnerAccessTransport.active!.confirmGuest('test-session');
          await expectLater(
            api.species('TH'),
            throwsA(isA<http.ClientException>()),
          );
          expect(calls, 4);
        },
        () => MockClient((r) async {
          calls++;
          if (r.url.path.endsWith('settings')) return _reply({}, 404);
          if (r.url.path.endsWith('/species')) return _reply({}, 503);
          return _reply({'species': _king, 'hotspot': _lake});
        }),
      );
    },
  );
  test('late settings get cannot undo a completed write', () async {
    final pending = Completer<http.Response>();
    await http.runWithClient(
      () async {
        final old = api.settings();
        await api.setEnabled(true);
        pending.complete(_reply({'available': true, 'enabled': false}));
        expect((await old).enabled, isTrue);
      },
      () => MockClient(
        (r) async => r.method == 'GET'
            ? pending.future
            : _reply({'available': true, 'enabled': true}),
      ),
    );
  });
}
