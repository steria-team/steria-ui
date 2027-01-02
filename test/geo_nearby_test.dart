import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:steriaf/api/owner_http.dart' as owner;
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/map/geo_nearby.dart';

const _fix = LatLng(59.934321, 30.335123);
const _distance = Distance(roundResult: false);
const _empty = FeaturePage([], false);

City _city(String id, LatLng center) => City(
  id: id,
  name: id,
  lat: center.latitude,
  lon: center.longitude,
  zoom: 12,
  bounds: [
    center.longitude - .5,
    center.latitude - .5,
    center.longitude + .5,
    center.latitude + .5,
  ],
);

CityFeature _feature(
  String id, {
  LatLng? point,
  List<List<List<LatLng>>> rings = const [],
}) => CityFeature(
  id: id,
  name: '',
  source: '',
  hasInfo: false,
  rings: rings,
  point: point,
);

CityFeature _house(int id, double meters) =>
    _feature('spb-osm-way-$id', point: _distance.offset(_fix, meters, 90));

class _Repository extends CityFeatureRepository {
  _Repository(this.respond);
  final Future<FeaturePage> Function(int call) respond;
  final boxes = <List<double>>[];

  @override
  Future<FeaturePage> features(String city, List<double> bounds, int zoom) {
    boxes.add(bounds);
    return respond(boxes.length);
  }
}

owner.OwnerAccessTransport _guest() {
  final policy = owner.OwnerAccessTransport(
    origin: Uri.parse(HouseRepository.baseUrl),
    currentSession: () => 'fixture',
    onDenied: () {},
  )..confirmGuest('fixture');
  final before = owner.OwnerAccessTransport.active;
  owner.OwnerAccessTransport.active = policy;
  addTearDown(() {
    policy.revoke();
    owner.OwnerAccessTransport.active = before;
  });
  return policy;
}

void main() {
  test(
    'guest reads a coarse viewport only, preserving the exact legacy point',
    () async {
      _guest();
      const id = 'spb-legacy-0123456789abcdef';
      final requests = <http.Request>[];
      final result = await http.runWithClient(
        () => loadNearby(CityFeatureRepository(), City.spb, _fix, 250),
        () => MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode({
              'type': 'FeatureCollection',
              'features': [
                {
                  'type': 'Feature',
                  'id': id,
                  'properties': {'source': 'how-old-is-this.house'},
                  'geometry': {
                    'type': 'Point',
                    'coordinates': [30.335123, 59.934321],
                  },
                },
              ],
            }),
            200,
          );
        }),
      );
      final request = requests.single;
      expect(request.method, 'GET');
      expect(request.url.path, '/v1/map/features');
      expect(request.url.queryParameters, {
        'city': 'spb',
        'zoom': '15',
        'bbox': '30.32900,59.93000,30.34300,59.93800',
      });
      expect(request.body, isEmpty);
      expect(request.headers['Authorization'], 'Bearer fixture');
      expect(result.partial, isFalse);
      expect(result.entries.single.feature.id, id);
      expect(result.entries.single.meters, 0);
    },
  );

  const manhattan = LatLng(40.748, -73.986);
  final nyc = _city('nyc', manhattan);
  Map<String, Object> marker(String id, {double lat = 40.748}) => {
    'type': 'Feature',
    'id': id,
    'properties': {},
    'geometry': {
      'type': 'Point',
      'coordinates': [manhattan.longitude, lat],
    },
  };

  for (final (reason, rejected) in [
    ('invalid geometry', marker('nyc-oti-1', lat: 95)),
    ('foreign ID', marker('msk-osm-way-1')),
  ]) {
    test(
      'repository skips $reason without reporting a confirmed empty area',
      () async {
        final repo = CityFeatureRepository();
        final requests = <http.Request>[];
        final result = await http.runWithClient(
          () => loadNearby(repo, nyc, manhattan, 500),
          () => MockClient((request) async {
            requests.add(request);
            return http.Response(
              jsonEncode({
                'features': [rejected],
              }),
              200,
            );
          }),
        );
        expect(requests.single.method, 'GET');
        expect(result.entries, isEmpty);
        expect(result.partial, isTrue);
      },
    );
  }

  test('skipped rows keep valid buildings without triggering tile splits or extra GETs', () async {
    final repo = CityFeatureRepository();
    var reads = 0;
    await http.runWithClient(
      () async {
        final page = await repo.features(nyc.id, [
          -73.99,
          40.74,
          -73.98,
          40.75,
        ], 15);
        expect(page.truncated, isFalse);
        expect(page.hasSkippedFeatures, isTrue);
        expect(page.features.single.id, 'nyc-oti-2');
        final result = await loadNearby(repo, nyc, manhattan, 500);
        expect(result.entries.single.feature.id, 'nyc-oti-2');
        expect(result.partial, isTrue);
        expect(reads, 2);
      },
      () => MockClient((request) async {
        reads++;
        return http.Response(
          jsonEncode({
            'features': [marker('nyc-oti-1', lat: 95), marker('nyc-oti-2')],
          }),
          200,
        );
      }),
    );
  });

  for (final radius in [250, 500, 1000, 2000]) {
    test(
      '$radius m fits server limits and covers the circle even near a grid edge',
      () async {
        for (final (city, point, id) in [
          ('spb', const LatLng(60.24899, 30.30199), 'spb-osm-relation-5'),
          ('msk', const LatLng(55.75101, 37.61801), 'msk-osm-way-1'),
          ('nyc', const LatLng(40.74899, -73.98601), 'nyc-oti-44'),
          ('bangkok', const LatLng(13.75101, 100.49801), 'bangkok-osm-way-82'),
          ('samui', const LatLng(9.50101, 99.99801), 'samui-osm-relation-1'),
        ]) {
          final inside = _feature(
            id,
            point: _distance.offset(point, radius - .2, 90),
          );
          final outside = _feature(
            id + '9',
            point: _distance.offset(point, radius + .2, 180),
          );
          final repo = _Repository(
            (_) async => FeaturePage([outside, inside], false),
          );
          final result = await loadNearby(
            repo,
            _city(city, point),
            point,
            radius,
          );
          final [west, south, east, north] = repo.boxes.single;
          int cells(double a, double b) =>
              (b / .005).floor() - (a / .005).floor() + 1;
          expect(
            cells(west, east) * cells(south, north),
            lessThanOrEqualTo(500),
          );
          expect(east - west, lessThan(.2));
          expect(north - south, lessThan(.2));
          for (var bearing = 0; bearing < 360; bearing += 15) {
            final edge = _distance.offset(point, radius, bearing);
            expect(edge.latitude, inInclusiveRange(south, north));
            expect(edge.longitude, inInclusiveRange(west, east));
          }
          expect(result.partial, isFalse);
          expect(result.entries.single.feature, same(inside));
          expect(result.entries.single.meters, radius);
        }
      },
    );
  }

  test('the circle includes its boundary in every direction', () async {
    for (final radius in [250, 500, 1000, 2000]) {
      final markers = [
        for (var bearing = 0; bearing < 360; bearing += 30)
          _feature(
            'spb-osm-way-${bearing + 1}',
            point: _distance.offset(_fix, radius, bearing),
          ),
      ];
      final repo = _Repository((_) async => FeaturePage(markers, false));
      final result = await loadNearby(repo, City.spb, _fix, radius);
      expect(result.entries.map((e) => e.feature), unorderedEquals(markers));
    }
  });

  test(
    'footprint distances use edges, holes and every multipolygon part',
    () async {
      List<LatLng> box(double west, double east, double height) {
        LatLng at(double x, double y) =>
            LatLng(_fix.latitude + y, _fix.longitude + x);
        return [
          at(west, -height),
          at(east, -height),
          at(east, height),
          at(west, height),
          at(west, -height),
        ];
      }

      final outer = box(-.01, .01, .01);
      final hole = box(-.001, .001, .001);
      final far = box(.006, .01, .01);
      final edge = box(.002, .01, .01);
      final multipart = _feature(
        'spb-osm-way-1',
        rings: [
          [far],
          [edge],
        ],
      );
      final courtyard = _feature(
        'spb-osm-way-2',
        rings: [
          [outer, hole],
        ],
      );
      final inside = _feature(
        'spb-osm-way-3',
        rings: [
          [outer],
        ],
      );
      final repo = _Repository(
        (_) async => FeaturePage([
          multipart,
          courtyard,
          inside,
          _feature(
            'spb-osm-way-4',
            rings: [
              [far],
            ],
          ),
        ], false),
      );
      final result = await loadNearby(repo, City.spb, _fix, 250);
      expect(result.entries.map((e) => e.feature), [
        inside,
        courtyard,
        multipart,
      ]);
      expect(result.entries.map((e) => e.meters), [0, 56, 112]);
      expect(result.partial, isFalse);
    },
  );

  test(
    'sorts before rounding, breaks ties by ID and deduplicates only by ID',
    () async {
      final a = _house(1, 30.3), b = _house(2, 30.1), c = _house(3, 30.1);
      final repo = _Repository((_) async => FeaturePage([c, a, b, a], false));
      final result = await loadNearby(repo, City.spb, _fix, 250);
      expect(result.entries.map((e) => e.feature), [b, c, a]);
      expect(result.entries.map((e) => e.meters), [30, 30, 30]);
      expect(result.partial, isFalse);
      expect(result.entries.clear, throwsUnsupportedError);
    },
  );

  test(
    'rejects cross-city, malformed and unlocatable rows, no detail lookup',
    () async {
      final valid = _house(10, 40);
      final repo = _Repository(
        (_) async => FeaturePage([
          for (final id in [
            '',
            'spb-legacy-123',
            'spb-osm-way-0',
            'msk-osm-way-7',
            'spb-osm-way-1/other',
            'nyc-oti-5',
            'null',
          ])
            _feature(id, point: _fix),
          _feature('spb-osm-way-2'),
          _feature('spb-osm-way-3', point: const LatLng(double.nan, 30)),
          _feature('spb-osm-way-4', rings: [[]]),
          _feature(
            'spb-osm-way-5',
            rings: [
              [
                [_fix],
              ],
            ],
          ),
          _feature(
            'spb-osm-way-6',
            rings: [
              [
                [_fix, const LatLng(91, 0), _fix, _fix],
              ],
            ],
          ),
          valid,
        ], false),
      );
      final result = await loadNearby(repo, City.spb, _fix, 500);
      expect(result.entries.single.feature, same(valid));
      expect(result.partial, isTrue);
      expect(repo.boxes, hasLength(1));
    },
  );

  test('a full page earns only one smaller read, both stay partial', () async {
    final first = _house(1, 800);
    final near = _house(2, 1);
    final repo = _Repository(
      (call) async => call == 1
          ? FeaturePage(List.filled(500, first), false)
          : FeaturePage([near, first], true),
    );
    final result = await loadNearby(repo, City.spb, _fix, 2000);
    expect(result.entries.map((e) => e.feature), [near, first]);
    expect(result.partial, isTrue);
    final [wide, small] = repo.boxes;
    for (var axis = 0; axis < 2; axis++) {
      expect(small[axis], greaterThan(wide[axis]));
      expect(small[axis + 2], lessThan(wide[axis + 2]));
      expect(
        small[axis] + small[axis + 2],
        closeTo(wide[axis] + wide[axis + 2], 1e-9),
      );
    }
  });

  test(
    'busy, empty, failed and partially failed reads remain distinct',
    () async {
      final repo = _Repository(
        (call) async => switch (call) {
          1 => const FeaturePage([], true),
          2 => _empty,
          4 => FeaturePage([_house(1, 20)], true),
          _ => throw StateError('offline'),
        },
      );
      Future<NearbyResult> load() => loadNearby(repo, City.spb, _fix, 500);
      final busy = await load();
      expect(busy.entries, isEmpty);
      expect(busy.partial, isTrue);
      final empty = await load();
      expect(empty.entries, isEmpty);
      expect(empty.partial, isFalse);
      await expectLater(load(), throwsStateError);
      final partial = await load();
      expect(partial.partial, isTrue);
      expect(partial.entries.single.meters, 20);
      expect(repo.boxes, hasLength(5));
    },
  );

  test(
    'simultaneous fixes share the area GET but use their own distances',
    () async {
      final pending = Completer<FeaturePage>();
      final repo = _Repository((_) => pending.future);
      final first = loadNearby(repo, City.spb, _fix, 250);
      final second = loadNearby(
        repo,
        City.spb,
        _distance.offset(_fix, 20, 0),
        250,
      );
      expect(repo.boxes, hasLength(1));
      pending.complete(FeaturePage([_house(1, 0)], false));
      expect((await first).entries.single.meters, 0);
      expect((await second).entries.single.meters, 20);
    },
  );

  test('cancelling during the first read prevents a second GET', () async {
    final pending = Completer<FeaturePage>();
    final repo = _Repository((_) => pending.future);
    var current = true;
    final result = loadNearby(
      repo,
      City.spb,
      _fix,
      500,
      isCurrent: () => current,
    );
    expect(repo.boxes, hasLength(1));
    current = false;
    pending.complete(FeaturePage([_house(1, 5)], true));
    await expectLater(result, throwsStateError);
    expect(repo.boxes, hasLength(1));
  });

  test('an already cancelled search never reads the viewport', () async {
    final repo = _Repository((_) async => _empty);
    await expectLater(
      loadNearby(repo, City.spb, _fix, 500, isCurrent: () => false),
      throwsStateError,
    );
    expect(repo.boxes, isEmpty);
  });

  test(
    'new session cannot join an old read or refine its late partial page',
    () async {
      final policy = _guest();
      final pending = Completer<FeaturePage>();
      final repo = _Repository(
        (call) async => call == 1 ? pending.future : _empty,
      );
      final old = loadNearby(repo, City.spb, _fix, 500);
      policy.confirmGuest('fixture');
      expect((await loadNearby(repo, City.spb, _fix, 500)).partial, isFalse);
      pending.complete(FeaturePage([_house(1, 5)], true));
      await expectLater(old, throwsStateError);
      expect(repo.boxes, hasLength(2));
    },
  );

  test(
    'city edges are partial, invalid input never leaves the device',
    () async {
      final repo = _Repository((_) async => _empty);
      final edge = await loadNearby(
        repo,
        City.spb,
        const LatLng(59.55, 29.4),
        500,
      );
      expect(edge.partial, isTrue);
      for (final (city, point, radius) in [
        (City.spb, _fix, 300),
        (City.spb, const LatLng(double.nan, 30), 250),
        (City.spb, const LatLng(55.75, 37.6), 250),
        (_city('unknown', _fix), _fix, 250),
      ]) {
        await expectLater(
          loadNearby(repo, city, point, radius),
          throwsArgumentError,
        );
      }
      expect(repo.boxes, hasLength(1));
    },
  );
}
