import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/birds/bird_explorer.dart';
import 'package:steriaf/bloc/birds/birds.dart';
import 'package:steriaf/bloc/map/geo_location.dart';
import 'package:steriaf/ui/widgets/bird_art.dart';
import 'package:steriaf/ui/widgets/bird_flow.dart';
import 'package:steriaf/ui/widgets/bird_markers.dart';
import 'package:steriaf/ui/widgets/bird_details.dart';

import 'launch.dart';
import 'map_tab_test.dart' show catalog, jsonResponse;

class _Fixture extends BirdApi {
  final requested = <String>[];
  final queue = <Completer<BirdData>>[];
  bool unavailable = false;
  bool enable = true;
  bool empty = false;
  bool defer = false;
  bool staleCatalogue = false;
  bool observationError = false;
  bool holdCatalogues = false;
  final catalogues = <Completer<BirdData>>[];
  String artwork = '';
  List<BirdMedia> photos = const [];
  @override
  Future<BirdSettings> settings() async =>
      BirdSettings(available: true, enabled: enable, audio: true);
  @override
  Future<BirdData> species(String region) async {
    requested.add('species/$region');
    if (holdCatalogues) {
      final pending = Completer<BirdData>();
      catalogues.add(pending);
      return pending.future;
    }
    if (unavailable) throw StateError('offline');
    return BirdData(
      stale: staleCatalogue,
      updatedAt: DateTime.utc(2026, 12, 28, 12),
      species: empty
          ? []
          : [
              BirdSpecies(
                code: 'king',
                iconUrl: artwork,
                photos: photos,
                name: 'Обыкновенный зимородок',
                english: 'Common Kingfisher',
                scientific: 'Alcedo atthis',
                lastSeen: birdToday,
                hasAudio: true,
                frequency: 2,
                family: 'Зимородковые',
              ),
              const BirdSpecies(
                code: 'egret',
                name: 'Белая цапля',
                scientific: 'Egretta garzetta',
                family: 'Цаплевые',
                frequency: 6,
              ),
              if (region == 'TH')
                const BirdSpecies(
                  code: 'far',
                  name: 'Другой зимородок',
                  scientific: 'Species test',
                ),
            ],
    );
  }

  @override
  Future<List<BirdRegion>> regions() async {
    if (unavailable) throw StateError('offline');
    return const [
      BirdRegion(code: 'TH', name: 'Таиланд'),
      BirdRegion(code: 'TH-84', name: 'Сураттани'),
      BirdRegion(code: 'TH-81', name: 'Краби'),
    ];
  }

  @override
  Future<BirdData> observations(String region, {bool notable = false}) async {
    requested.add('obs/$region/$notable');
    if (observationError) throw StateError('offline');
    return BirdData(
      observations: empty
          ? []
          : [
              BirdObservation(
                code: 'king',
                lat: 9.512,
                lng: 100.055,
                notable: notable,
                observedAt: birdToday,
              ),
              BirdObservation(
                code: 'egret',
                lat: 9.51,
                lng: 100.01,
                observedAt: birdToday.subtract(const Duration(days: 15)),
              ),
            ],
    );
  }

  @override
  Future<BirdData> hotspots(String region) async {
    requested.add('places/$region');
    return BirdData(hotspots: empty ? [] : [_lake]);
  }

  @override
  Future<BirdData> nearby(double lat, double lng, int radius) async {
    requested.add('nearby/$radius');
    if (defer) {
      final task = Completer<BirdData>();
      queue.add(task);
      return task.future;
    }
    if (unavailable) throw StateError('offline');
    return const BirdData(hotspots: [_far, _lake]);
  }

  @override
  Future<BirdData> detail(String code, String region) async => BirdData(
    species: [
      (await species(region)).species.firstWhere((s) => s.code == code),
    ],
  );
  @override
  Future<BirdData> place(String id) async => const BirdData(hotspots: [_lake]);
}

const _lake = BirdPlace(
  id: 'L1',
  name: 'Озеро Чавенг',
  lat: 9.512,
  lng: 100.055,
  speciesCount: 86,
  distanceKm: .65,
  topSpecies: 'king',
);
const _far = BirdPlace(
  id: 'L2',
  name: 'Дальнее озеро',
  lat: 9.53,
  lng: 100.024,
  distanceKm: 7,
);
const _fix = LatLng(9.512, 100.055);
Finder _key(String k) => find.byKey(ValueKey(k));
Future<void> _tap(WidgetTester t, String k) async {
  final target = _key(k);
  expect(target, findsOneWidget, reason: k);
  if (target.hitTestable().evaluate().isEmpty) {
    await t.ensureVisible(target);
    await t.pumpAndSettle();
  }
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> _shell(
  WidgetTester t,
  _Fixture api,
  Future<void> Function() run, {
  String design = 'glass',
  double width = 390,
  bool denied = false,
  bool reduced = false,
  double scale = 1,
}) async {
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  BuiltInMapCachingProvider.getOrCreateInstance(
    cacheDirectory: '.dart_tool/bird_map_test',
    readOnly: true,
  );
  SharedPreferences.setMockInitialValues({
    'location.cities': jsonEncode(catalog),
    'location.enabled': true,
    'location.city': 'samui',
    'appearance.design': design,
    'appearance.mapHome': true,
    'appearance.mapStyle': 'osm',
    'appearance.animations': !reduced,
  });
  final requests = <String>[];
  await http.runWithClient(
    () async {
      await launch(
        t,
        loadCities: true,
        width: width,
        precacheFeaturedPhotos: false,
        wrap: (app) => RepositoryProvider<BirdApi>.value(
          value: api,
          child: RepositoryProvider<Future<GeoFix> Function()>.value(
            value: () async {
              if (denied) throw GeoFailure.denied;
              return const GeoFix(_fix, 8);
            },
            child: app,
          ),
        ),
      );
      await run();
      expect(
        requests.where(
          (p) =>
              p.contains('suggest') ||
              p.contains('/research') ||
              !p.startsWith('GET'),
        ),
        isEmpty,
      );
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
    () => MockClient((r) async {
      requests.add('${r.method} ${r.url.path}');
      if (r.url.path == '/v1/cities') return jsonResponse(catalog);
      if (r.url.path == '/v1/map/features')
        return jsonResponse({'type': 'FeatureCollection', 'features': []});
      return http.Response('', 404);
    }),
  );
}

BirdFlow _resumeFlow(BirdExplorer data) => BirdFlow(
  data,
  () => throw StateError('refresh must not read the camera'),
  (_, _) => fail('refresh moved the map'),
  () async => throw StateError('refresh must not request a location'),
);

void main() {
  testWidgets(
    'PWA resume renews visible species and observations at 30 minutes without moving the panel',
    (t) async {
      var now = DateTime.utc(2027, 1, 2);
      final api = _Fixture();
      final data = BirdExplorer(api, 'TH-84', clock: () => now);
      final flow = _resumeFlow(data);
      await t.pump();
      flow.show(BirdPanel.search);
      flow.input.text = 'зимородок';
      flow.setQuery(flow.input.text);
      final old = data.observations;
      final detent = flow.sheet.detent;
      api.requested.clear();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      now = now.add(const Duration(minutes: 29, seconds: 59));
      await t.pump();
      expect(api.requested, isEmpty);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(api.requested, isEmpty);
      now = now.add(const Duration(seconds: 1));
      api.observationError = true;
      flow.didChangeAppLifecycleState(AppLifecycleState.resumed);
      flow.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await t.pump();
      expect(api.requested, ['species/TH-84', 'obs/TH-84/false']);
      expect(data.observations, same(old));
      expect(data.failed(), isTrue);
      expect(data.stale(), isNotNull);
      expect(flow.panel, BirdPanel.search);
      expect(flow.sheet.detent, detent);
      expect(flow.input.text, 'зимородок');
      expect(data.query, 'зимородок');
      api.observationError = false;
      data.retryVisible();
      await t.pump();
      expect(api.requested, [
        'species/TH-84',
        'obs/TH-84/false',
        'obs/TH-84/false',
      ]);
      expect(data.observations, isNot(same(old)));
      expect(data.failed(), isFalse);
      flow.dispose();
      now = now.add(const Duration(days: 2));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(api.requested, hasLength(3));
    },
  );

  testWidgets(
    'PWA catalogues refresh newly synced media and encounters after 30 minutes, hidden regions lazily',
    (t) async {
      var now = DateTime.utc(2027, 1, 2);
      final api = _Fixture()..artwork = 'https://example.invalid/first.png';
      final data = BirdExplorer(api, 'TH-84', clock: () => now);
      final flow = _resumeFlow(data);
      addTearDown(flow.dispose);
      flow.show(BirdPanel.catalogue);
      flow.chooseRegion('TH');
      flow.chooseRegion('TH-81');
      await t.pump();
      data.change(() => data.order = BirdOrder.name);
      final detent = flow.sheet.detent;
      api.requested.clear();
      api.artwork = 'https://example.invalid/second.png';
      now = now.add(const Duration(minutes: 30));
      flow.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await t.pump();
      expect(
        api.requested,
        unorderedEquals(['species/TH-84', 'obs/TH-84/false', 'species/TH-81']),
      );
      expect(data.local.first.iconUrl, api.artwork);
      expect(
        data.matching('TH-81').firstWhere((s) => s.code == 'king').iconUrl,
        api.artwork,
      );
      expect(data.order, BirdOrder.name);
      expect(flow.sheet.detent, detent);
      expect(flow.panel, BirdPanel.catalogue);
      expect(data.region, 'TH-81');
      flow.chooseRegion('TH');
      await t.pump();
      expect(api.requested.where((x) => x == 'species/TH'), hasLength(1));
      expect(
        data.matching('TH').firstWhere((s) => s.code == 'king').iconUrl,
        api.artwork,
      );
      api.requested.clear();
      flow.reset();
      flow.show(BirdPanel.search);
      flow.setQuery('king');
      flow.sheet.showFull();
      now = now.add(const Duration(days: 1));
      flow.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await t.pump();
      expect(
        api.requested,
        unorderedEquals([
          'species/TH-84',
          'obs/TH-84/false',
          'places/TH-84',
          'species/TH',
        ]),
      );
      expect(flow.national, isTrue);
    },
  );

  testWidgets(
    'PWA ignores obsolete responses and counts time from the request start',
    (t) async {
      var now = DateTime.utc(2027, 1, 2);
      final api = _Fixture()..holdCatalogues = true;
      final data = BirdExplorer(api, 'TH-84', clock: () => now);
      final flow = _resumeFlow(data);
      addTearDown(flow.dispose);
      await t.pump();
      now = now.add(const Duration(minutes: 29, seconds: 59));
      flow.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await t.pump();
      expect(api.catalogues, hasLength(1));
      now = now.add(const Duration(seconds: 1));
      flow.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await t.pump();
      expect(api.catalogues, hasLength(2));
      api.catalogues[1].complete(
        const BirdData(
          species: [BirdSpecies(code: 'current', name: 'Рыжий вид')],
        ),
      );
      await t.pump();
      api.catalogues.first.complete(
        const BirdData(
          species: [BirdSpecies(code: 'old', name: 'Прошлый вид')],
        ),
      );
      await t.pump();
      expect(data.local.single.code, 'current');
      expect(data.loading(), isFalse);
      expect(data.failed(), isFalse);
      now = now.add(const Duration(minutes: 30));
      flow.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await t.pump();
      now = now.add(const Duration(minutes: 30));
      api.catalogues[2].complete(const BirdData());
      await t.pump();
      flow.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await t.pump();
      expect(api.catalogues, hasLength(4));
      api.catalogues.last.complete(const BirdData());
      await t.pump();
    },
  );

  testWidgets(
    'PWA nearby uses the last centre and radius without a GPS prompt or camera fit',
    (t) async {
      var now = DateTime.utc(2027, 1, 2);
      final api = _Fixture();
      final data = BirdExplorer(api, 'TH-84', clock: () => now);
      final flow = _resumeFlow(data);
      addTearDown(flow.dispose);
      flow.show(BirdPanel.nearby);
      await data.around(_fix, 10, fromMap: true);
      final detent = flow.sheet.detent;
      api.requested.clear();
      now = now.add(const Duration(days: 1));
      api.unavailable = true;
      flow.didChangeAppLifecycleState(AppLifecycleState.hidden);
      expect(api.requested, isEmpty);
      flow.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await t.pump();
      expect(data.nearbyFailed, isTrue);
      expect(data.nearby, [_lake, _far]);
      expect(data.manual, isTrue);
      expect(data.origin, _fix);
      expect(flow.panel, BirdPanel.nearby);
      expect(flow.sheet.detent, detent);
      expect(api.requested.where((x) => x == 'nearby/10'), hasLength(1));
      api.unavailable = false;
      data.refreshNearby(retry: true);
      await t.pump();
      expect(data.nearbyFailed, isFalse);
      expect(api.requested.where((x) => x == 'nearby/10'), hasLength(2));
    },
  );

  testWidgets(
    'stale server catalogue keeps the map and provides a targeted retry',
    (t) async {
      final api = _Fixture()..staleCatalogue = true;
      await _shell(t, api, () async {
        await _tap(t, 'bird-mode');
        expect(find.textContaining('Обновлено:'), findsOneWidget);
        expect(find.byType(BirdMarkers), findsOneWidget);
        api.requested.clear();
        api.staleCatalogue = false;
        await t.tap(find.text('Повторить'));
        await t.pumpAndSettle();
        expect(api.requested, ['species/TH-84']);
        expect(find.textContaining('Обновлено:'), findsNothing);
      });
    },
  );

  test(
    'Artwork is species-specific, with eBird fallback only on missing names',
    () {
      final species = {
        'comkin1': ('Alcedo atthis', BirdArt.kingfisher),
        'whtkin2': ('Halcyon smyrnensis', BirdArt.whiteThroated),
        'commyn': ('Acridotheres tristis', BirdArt.myna),
        'litegr': ('Egretta garzetta', BirdArt.egret),
        'rewbul': ('Pycnonotus jocosus', BirdArt.bulbul),
      };
      for (final entry in species.entries) {
        expect(BirdArt.forSpecies(entry.value.$1), entry.value.$2);
        expect(BirdArt.forSpecies('', entry.key), entry.value.$2);
      }
      expect(BirdArt.forSpecies('Egretta thula', 'litegr'), isNull);
      expect(BirdArt.forSpecies('', 'unknown'), isNull);
    },
  );
  test(
    'Nearby fitting leaves space for position and pins on short screens',
    () {
      for (final height in [568.0, 640.0, 788.0, 844.0]) {
        final room = height - 48 - 8;
        expect(room - BirdFlow.nearbyHeight(room), greaterThanOrEqualTo(240));
      }
      expect(BirdFlow.nearbyHeight(788 - 48 - 8), 442);
    },
  );
  test('Thai day boundaries, names and grouping remain deterministic', () {
    expect(birdProvince('samui'), 'TH-84');
    expect(birdProvince('bangkok'), 'TH-10');
    expect(birdProvince('spb'), isNull);
    final now = DateTime.utc(2027, 1, 2, 3, 5);
    expect(birdSeen(now, now), 'Сегодня, 03:05');
    expect(birdSeen(now.subtract(const Duration(days: 1)), now), 'Вчера');
    expect(birdSeen(now.subtract(const Duration(days: 30)), now), '3 дек.');
    expect(birdSeen(now.subtract(const Duration(days: 31)), now), 'Давно');
    expect(birdSeen(null, now), 'Давно');
    expect([1, 2, 5, 11, 13, 14, 21, 104].map(speciesCount), [
      '1 вид',
      '2 вида',
      '5 видов',
      '11 видов',
      '13 видов',
      '14 видов',
      '21 вид',
      '104 вида',
    ]);
    final pins = <BirdPin>[
      (point: _fix, bird: null, place: _lake),
      (point: const LatLng(9.6, 100.03), bird: null, place: _far),
      (point: const LatLng(10, 101), bird: null, place: _far),
    ];
    final groups = clusterBirds(
      pins,
      (p) => Offset(p.latitude * 100, p.longitude * 100),
    );
    expect(groups.map((g) => g.pins.length), [2, 1]);
    expect(groups.first.pins.first.place, _lake);
  });
  test('Cache keeps data on retry, province requests and late radius results stay isolated', () async {
    final api = _Fixture();
    final data = BirdExplorer(api, 'TH-84')
      ..loadMap()
      ..loadMap();
    await Future<void>.delayed(Duration.zero);
    expect(api.requested.length, 3);
    expect(data.matching('TH-84').first.code, 'king');
    for (final order in [
      BirdOrder.name,
      BirdOrder.family,
      BirdOrder.frequency,
    ]) {
      data.order = order;
      expect(
        data.matching('TH-84').first.code,
        order == BirdOrder.family ? 'king' : 'egret',
      );
    }
    data.audioOnly = true;
    expect(data.matching('TH-84').single.code, 'king');
    data.audioOnly = false;
    data.setNotable(true);
    await Future<void>.delayed(Duration.zero);
    expect(data.matching('TH-84').single.code, 'king');
    expect(data.recent(birdToday), hasLength(1));
    data.selectRegion('TH-81');
    await data.loadRegions();
    expect(data.regionName, 'Краби');
    data.selectRegion('TH');
    expect(data.regionName, 'Весь Таиланд');
    data.selectRegion(null);
    expect(data.regionName, 'Область карты');
    final bounds = LatLngBounds(const LatLng(9, 99), const LatLng(10, 101));
    expect(data.onMap(bounds, birdToday).single.code, 'king');
    expect(
      BirdMarkers.points(data, false, birdToday, 15).single.bird?.code,
      'king',
    );
    data.setNotable(false);
    expect(
      BirdMarkers.points(data, false, birdToday, 11).single.place?.id,
      'L1',
    );
    final contextPins = BirdMarkers.points(
      data,
      false,
      birdToday,
      11,
      preferSightings: true,
    );
    expect(contextPins.single.bird?.code, 'king');
    expect(contextPins.single.place, isNull);
    api.unavailable = true;
    data.loadMap(retry: true);
    await Future<void>.delayed(Duration.zero);
    expect(data.failed(), isTrue);
    expect(data.stale(), isNotNull);
    expect(data.local, hasLength(2));
    await data.locate(() async => throw GeoFailure.denied);
    expect(data.locationFailed, isTrue);
    await data.around(_fix, 5);
    expect(data.nearbyFailed, isTrue);
    api.unavailable = false;
    data.loadMap(retry: true);
    await Future<void>.delayed(Duration.zero);
    expect(data.failed(), isFalse);
    expect(data.stale(), isNull);
    api.defer = true;
    final first = data.around(_fix, 1);
    final second = data.around(_fix, 10);
    api.queue.last.complete(const BirdData(hotspots: [_far, _lake]));
    await second;
    api.queue.first.complete(const BirdData());
    await first;
    expect(data.nearby, [_lake, _far]);
    expect(data.radius, 10);
    data.dispose();
  });
  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design: same map and camera, scoped search, nearby and controls',
      (t) async {
        final api = _Fixture();
        await _shell(
          t,
          api,
          () async {
            final map = t
                .widget<FlutterMap>(find.byType(FlutterMap))
                .mapController!;
            final initial = map.camera;
            await _tap(t, 'bird-mode');
            expect(_key('map-home-search-input'), findsNothing);
            expect(_key('bird-nearby'), findsOneWidget);
            expect(find.byType(BirdMarkers), findsOneWidget);
            expect(map.camera.center, initial.center);
            expect(map.camera.zoom, initial.zoom);
            await _tap(t, 'bird-search-input');
            expect(
              t
                  .widget<CupertinoTextField>(_key('bird-search-input'))
                  .focusNode!
                  .hasFocus,
              isTrue,
            );
            // Keep one editing connection throughout human-speed input.
            // enterText() on each character would refocus and mask focus loss.
            final editor = _key('bird-search-input');
            for (final value in ['A', 'Al', 'Alc', 'Alce', 'Alced', 'Alcedo']) {
              t.testTextInput.updateEditingValue(
                TextEditingValue(
                  text: value,
                  selection: TextSelection.collapsed(offset: value.length),
                ),
              );
              await t.pumpAndSettle();
              expect(
                t.widget<CupertinoTextField>(editor).focusNode!.hasFocus,
                isTrue,
              );
              expect(
                t.widget<CupertinoTextField>(editor).controller!.text,
                value,
              );
            }
            expect(_key('bird-species-king'), findsOneWidget);
            expect(_key('bird-species-egret'), findsNothing);
            await _tap(t, 'bird-expand');
            expect(api.requested, contains('species/TH'));
            await t.enterText(_key('bird-search-input'), 'зимородок');
            await t.pumpAndSettle();
            expect(_key('bird-species-far'), findsOneWidget);
            await _tap(t, 'bird-species-king');
            expect(find.byType(BirdDetails), findsOneWidget);
            expect(_key('map-selected-pin'), findsOneWidget);
            expect(_key('geo-locate'), findsOneWidget);
            expect(
              t.widget<BirdDetails>(find.byType(BirdDetails)).origin,
              initial.center,
            );
            await _tap(t, 'building-mode');
            expect(find.byType(BirdDetails), findsNothing);
            expect(
              t.widget<FlutterMap>(find.byType(FlutterMap)).mapController,
              same(map),
            );
            expect(_key('map-home-search-input'), findsOneWidget);
            await _tap(t, 'bird-mode');
            await _tap(t, 'bird-nearby');
            expect(find.text('Места наблюдения'), findsOneWidget);
            expect(_key('bird-place-L1'), findsOneWidget);
            expect(_key('bird-place-L2'), findsNothing);
            await _tap(t, 'bird-radius-10');
            expect(_key('bird-place-L2'), findsOneWidget);
            await _tap(t, 'bird-place-L1');
            expect(find.byType(BirdDetails), findsOneWidget);
            expect(_key('bird-selected-place'), findsOneWidget);
            expect(
              t.widget<BirdDetails>(find.byType(BirdDetails)).origin,
              _fix,
            );
          },
          design: design,
          width: design == 'glass' ? 390 : 320,
          reduced: design == 'classic',
        );
      },
    );
  }
  for (final design in ['glass', 'classic']) {
    testWidgets('$design large text source targets do not cover bird actions', (
      t,
    ) async {
      await _shell(
        t,
        _Fixture(),
        () async {
          await _tap(t, 'bird-mode');
          final osm = t.getRect(_key('map-credits'));
          final ebird = t.getRect(_key('bird-ebird-credit'));
          final nearby = t.getRect(_key('bird-nearby'));
          expect(osm.overlaps(ebird), isFalse);
          expect(osm.height, greaterThanOrEqualTo(44));
          expect(ebird.height, greaterThanOrEqualTo(44));
          expect(osm.overlaps(nearby), isFalse);
          expect(ebird.overlaps(nearby), isFalse);
          for (final rect in [osm, ebird, nearby]) {
            expect(rect.left, greaterThanOrEqualTo(0));
            expect(rect.right, lessThanOrEqualTo(320));
            expect(rect.top, greaterThanOrEqualTo(0));
            expect(rect.bottom, lessThanOrEqualTo(844));
          }
        },
        design: design,
        width: 320,
        scale: 1.7,
        reduced: true,
      );
    });
  }
  testWidgets(
    'Reconnect from the map, search provinces and restore the map area',
    (t) async {
      final api = _Fixture()..unavailable = true;
      await _shell(t, api, () async {
        await _tap(t, 'bird-mode');
        expect(
          find.textContaining('Не удалось обновить данные о птицах'),
          findsOneWidget,
        );
        api.unavailable = false;
        await t.tap(find.text('Повторить'));
        await t.pumpAndSettle();
        expect(
          find.textContaining('Не удалось обновить данные о птицах'),
          findsNothing,
        );
        expect(api.requested.where((s) => s == 'species/TH-84'), hasLength(2));
        await _tap(t, 'bird-filters');
        await _tap(t, 'bird-area');
        await _tap(t, 'bird-region');
        await t.enterText(_key('bird-region-search'), 'кра');
        await t.pumpAndSettle();
        expect(_key('bird-region-TH-84'), findsNothing);
        await _tap(t, 'bird-region-TH-81');
        expect(find.text('Краби'), findsOneWidget);
        expect(find.text('Давно не видели'), findsOneWidget);
        await _tap(t, 'bird-region');
        expect(_key('bird-region-map'), findsNothing);
        await _tap(t, 'bird-back');
        expect(find.text('Краби'), findsOneWidget);
        await _tap(t, 'bird-back');
        expect(find.text('Область карты'), findsOneWidget);
        await _tap(t, 'bird-back');
        expect(find.text('Фильтры'), findsOneWidget);
        await _tap(t, 'map-home-filter-close');
        await _tap(t, 'geo-locate');
        expect(
          t
              .widget<FlutterMap>(find.byType(FlutterMap))
              .mapController!
              .camera
              .center
              .latitude,
          closeTo(_fix.latitude, 0.0001),
        );
      });
    },
  );
  testWidgets(
    'Region picker, audio and notable filters, denied location fallback',
    (t) async {
      final api = _Fixture();
      await _shell(t, api, () async {
        await _tap(t, 'bird-mode');
        await _tap(t, 'bird-filters');
        await _tap(t, 'bird-audio-only');
        await _tap(t, 'bird-notable');
        expect(api.requested, contains('obs/TH-84/true'));
        await _tap(t, 'bird-area');
        await _tap(t, 'bird-region');
        await _tap(t, 'bird-region-TH-84');
        expect(find.text('Сураттани'), findsOneWidget);
        await _tap(t, 'bird-close');
        await _tap(t, 'bird-nearby');
        expect(find.textContaining('Не удалось определить'), findsOneWidget);
        await _tap(t, 'bird-use-center');
        expect(find.text('Рядом с точкой'), findsOneWidget);
      }, denied: true);
    },
  );
  testWidgets(
    'Search clear retains focus, cancel and filter state use distinct targets',
    (t) async {
      await _shell(t, _Fixture(), () async {
        await _tap(t, 'bird-mode');
        final indicator = _key('bird-filter-dot');
        expect(indicator, findsNothing);
        await _tap(t, 'bird-search-input');
        await t.enterText(_key('bird-search-input'), 'king');
        await t.pumpAndSettle();
        expect(
          t.widget<Text>(find.text('Отмена')).style?.fontSize ??
              DefaultTextStyle.of(t.element(find.text('Отмена')))
                  .style
                  .fontSize,
          17,
        );
        expect(
          t.getSize(_key('bird-clear')).shortestSide,
          greaterThanOrEqualTo(44),
        );
        await _tap(t, 'bird-clear');
        final input = t.widget<CupertinoTextField>(_key('bird-search-input'));
        expect(input.controller!.text, isEmpty);
        expect(input.focusNode!.hasFocus, isTrue);
        expect(_key('bird-clear'), findsNothing);
        await t.tap(find.text('Отмена'));
        await t.pumpAndSettle();
        await _tap(t, 'bird-filters');
        expect(indicator, findsOneWidget);
        expect(
          find.descendant(
            of: _key('map-home-markers-none'),
            matching: find.byIcon(Icons.location_off_outlined),
          ),
          findsOneWidget,
        );
        await _tap(t, 'map-home-markers-none');
        await _tap(t, 'map-home-markers-illustrations');
        expect(
          find.descendant(
            of: _key('bird-area'),
            matching: find.byIcon(CupertinoIcons.placemark),
          ),
          findsOneWidget,
        );
        await _tap(t, 'map-home-filter-close');
        expect(indicator, findsNothing);
        await _tap(t, 'bird-filters');
        await _tap(t, 'bird-audio-only');
        await _tap(t, 'bird-filters');
        expect(indicator, findsOneWidget);
      }, width: 384);
    },
  );
  testWidgets(
    'Region captions flow as one compact line with distinct accessible links',
    (t) async {
      final api = _Fixture()
        ..photos = const [
          BirdMedia(
            author: 'Ava',
            license: 'CC0',
            source: 'Wiki',
            sourceUrl: 'https://www.inaturalist.org/photos/1',
            licenseUrl: 'https://creativecommons.org/licenses/by/4.0/',
          ),
        ];
      await _shell(t, api, () async {
        await _tap(t, 'bird-mode');
        await _tap(t, 'bird-filters');
        await _tap(t, 'bird-area');
        await _tap(t, 'bird-region');
        await _tap(t, 'bird-region-TH-84');
        final author = t.getRect(find.text('Ava · '));
        final license = t.getRect(find.text('CC0 · '));
        final source = t.getRect(find.text('Wiki'));
        expect(author.top, closeTo(license.top, .5));
        expect(source.top, closeTo(license.top, .5));
        expect(license.left - author.right, inInclusiveRange(0, 10));
        expect(source.left - license.right, inInclusiveRange(0, 10));
        expect(
          author.left,
          closeTo(t.getTopLeft(find.text('Alcedo atthis')).dx, .5),
        );
        expect(source.right, lessThan(t.getTopLeft(find.text('Сегодня')).dx));
      }, width: 430);
    },
  );
  testWidgets(
    'Map scope opens the city province and nearby back preserves the origin',
    (t) async {
      await _shell(t, _Fixture(), () async {
        await _tap(t, 'bird-mode');
        await _tap(t, 'bird-nearby');
        final middle = t.getCenter(find.text('Места наблюдения'));
        final close = t.getCenter(_key('bird-close'));
        expect(middle.dx, closeTo(192, .5));
        expect(close.dx, closeTo(348, .5));
        expect(close.dy, closeTo(middle.dy, .5));
        expect(
          t.getSize(_key('bird-close')).shortestSide,
          greaterThanOrEqualTo(44),
        );
        await _tap(t, 'bird-area');
        expect(_key('bird-back'), findsOneWidget);
        expect(t.getSize(_key('bird-region')).height, greaterThanOrEqualTo(44));
        await _tap(t, 'bird-region');
        expect(find.text('Область карты'), findsNothing);
        final current = _key('bird-region-TH-84');
        expect(
          find.descendant(
            of: current,
            matching: find.byIcon(CupertinoIcons.check_mark),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: current, matching: find.text('Самуи')),
          findsOneWidget,
        );
        await _tap(t, 'bird-region-TH-84');
        expect(find.text('Сураттани'), findsOneWidget);
        expect(find.text('Виды провинции'), findsOneWidget);
        expect(find.text('Источники и лицензии').hitTestable(), findsOneWidget);
        expect(find.byIcon(CupertinoIcons.arrow_up_arrow_down), findsOneWidget);
        await _tap(t, 'bird-order');
        await t.tap(find.text('По алфавиту'));
        await t.pumpAndSettle();
        expect(find.text('По алфавиту'), findsOneWidget);
        await _tap(t, 'bird-back');
        expect(find.text('Область карты'), findsOneWidget);
        await _tap(t, 'bird-back');
        expect(find.text('Места наблюдения'), findsOneWidget);
        expect(_key('bird-place-L1'), findsOneWidget);
      }, width: 384);
    },
  );
  testWidgets(
    'Changing mode ignores a late nearby result and keeps the current camera',
    (t) async {
      final api = _Fixture()..defer = true;
      await _shell(t, api, () async {
        await _tap(t, 'bird-mode');
        await _tap(t, 'bird-nearby');
        expect(api.queue, hasLength(1));
        await _tap(t, 'building-mode');
        final map = t
            .widget<FlutterMap>(find.byType(FlutterMap))
            .mapController!;
        final before = map.camera;
        api.queue.single.complete(const BirdData(hotspots: [_far, _lake]));
        await t.pumpAndSettle();
        expect(map.camera.center, before.center);
        expect(map.camera.zoom, before.zoom);
        expect(_key('bird-place-L1'), findsNothing);
        expect(_key('map-home-search-input'), findsOneWidget);
      });
    },
  );
  testWidgets(
    'Feature disabled keeps existing search and does not load catalogue',
    (t) async {
      final api = _Fixture()..enable = false;
      await _shell(t, api, () async {
        expect(_key('bird-mode'), findsNothing);
        expect(_key('map-home-search-input'), findsOneWidget);
        expect(api.requested, isEmpty);
      });
    },
  );
}
