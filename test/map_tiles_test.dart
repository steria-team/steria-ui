import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/map/map_tiles.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/map_contour_layer.dart';

CityFeature _house(String id) => CityFeature(
  id: id, name: id, source: '', hasInfo: false, rings: const [], point: const LatLng(0, 0));

class _Server {
  final asked = <MapTile>[];
  final answers = <MapTile, Completer<FeaturePage>>{};
  var changes = 0;
  late final store = MapTileStore(
    load: (tile) {
      asked.add(tile);
      return (answers[tile] = Completer()).future;
    },
    onChanged: () => changes++,
  );

  Future<void> answer(MapTile tile, List<String> ids, {bool truncated = false}) async {
    answers.remove(tile)!.complete(FeaturePage([...ids.map(_house)], truncated));
    await pumpEventQueue();
  }

  Future<void> answerAll() async {
    while (answers.isNotEmpty) {
      final tile = answers.keys.first;
      await answer(tile, ['${tile.x}/${tile.y}']);
    }
  }
}

MapArea _inside(MapTile tile) {
  final area = tile.area;
  final w = (area.east - area.west) / 4, h = (area.north - area.south) / 4;
  return (west: area.west + w, south: area.south + h, east: area.east - w, north: area.north - h);
}

MapArea _grown(MapArea area, double by) => (
  west: area.west - by, south: area.south - by, east: area.east + by, north: area.north + by);

void main() {
  final home = MapTile.at(15, 37.655, 55.77);

  test('a square contains its point and is covered by its quarters', () {
    final area = home.area;
    expect(37.655, inInclusiveRange(area.west, area.east));
    expect(55.77, inInclusiveRange(area.south, area.north));
    expect(home.parts.map((it) => it.area.west).reduce((a, b) => a < b ? a : b), closeTo(area.west, 1e-9));
    expect(home.parts.map((it) => it.area.north).reduce((a, b) => a > b ? a : b), closeTo(area.north, 1e-9));
  });

  test('visible squares come first, the surroundings silently, each only once', () async {
    final server = _Server();
    final view = _inside(home);
    server.store.want(view, _grown(view, .008));
    expect(server.asked.first, home);
    expect(server.asked, hasLength(6), reason: 'no more at the same time');
    expect(server.store.visibleLoading, isTrue);
    await server.answer(home, ['a']);
    expect(server.store.visibleLoading, isFalse);
    expect(server.store.page!.features.single.id, 'a');
    await server.answerAll();
    final asked = server.asked.length;
    expect(server.asked.toSet(), hasLength(asked));

    // One square further and back: the screen itself needs no loading.
    final next = _inside(MapTile(15, home.x + 1, home.y));
    server.store.want(next, _grown(next, .008));
    expect(server.store.visibleLoading, isFalse);
    await server.answerAll();
    final after = server.asked.length;
    server.store.want(view, _grown(view, .008));
    expect(server.asked, hasLength(after));
    expect(identical(server.store.page, server.store.page), isTrue);
  });

  test('an answer that arrives after the map has left is kept', () async {
    final server = _Server();
    final view = _inside(home), far = _inside(MapTile(15, home.x + 9, home.y));
    server.store.want(view, view);
    server.store.want(far, far);
    await server.answer(home, ['a']);
    server.store.want(view, view);
    expect(server.asked.where((it) => it == home), hasLength(1));
    expect(server.store.page!.features.single.id, 'a');
  });

  test('a crowded square is completed by its quarters without repeats', () async {
    final server = _Server();
    final view = home.area;
    server.store.want(_inside(home), _inside(home));
    await server.answer(home, ['a', 'b'], truncated: true);
    expect(server.asked.skip(1).toSet(), home.parts.toSet());
    expect(server.store.page!.features.map((it) => it.id), ['a', 'b']);
    for (final (i, part) in home.parts.indexed) {
      await server.answer(part, ['a', 'part$i']);
    }
    expect(server.store.page!.features.map((it) => it.id), ['a', 'part0', 'part1', 'part2', 'part3']);
    expect(server.store.page!.truncated, isFalse);
    expect(server.store.visibleLoading, isFalse);
    expect(view.west, lessThan(view.east));
  });

  testWidgets('a busy server is asked again, not believed to have no buildings', (tester) async {
    final server = _Server();
    server.store.want(_inside(home), _inside(home));
    await tester.runAsync(() => server.answer(home, const [], truncated: true));
    expect(server.store.visibleLoading, isTrue);
    expect(server.store.page, isNull);
    server.store.dispose();
  });

  test('failure is reported for the screen only and repaired by a retry', () async {
    final server = _Server();
    server.store.want(_inside(home), _inside(home));
    server.answers.remove(home)!.completeError(StateError('offline'));
    await pumpEventQueue();
    expect(server.store.visibleFailed, isTrue);
    expect(server.asked, hasLength(1), reason: 'no automatic storm');
    server.store.retry();
    await server.answer(home, ['a']);
    expect(server.store.visibleFailed, isFalse);
  });

  test('new facts reload only the squares with this building', () async {
    final server = _Server();
    final view = _inside(home);
    server.store.want(view, _grown(view, .008));
    await server.answerAll();
    final before = server.asked.length;
    expect(server.store.invalidate('${home.x}/${home.y}'), isTrue);
    server.store.refresh();
    expect(server.asked.skip(before), [home]);
    // A change during the request makes its answer old as well.
    server.store.invalidate('${home.x}/${home.y}');
    await server.answer(home, ['${home.x}/${home.y}']);
    expect(server.store.hasStale, isTrue);
  });

  testWidgets('outlines are asked for and shown while the finger still moves the map', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    const city = City(id: 'samui', name: 'Samui', lat: 9.5, lon: 100, zoom: 16,
      bounds: [99.8, 9.3, 100.2, 9.7], footprints: true);
    SharedPreferences.setMockInitialValues({
      'location.cities': json.encode({'cities': [City.spb.toJson(), city.toJson()]}),
      'location.city': 'samui',
    });
    final cities = await CityCubit.load();
    addTearDown(cities.close);
    final squares = <String>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(BlocProvider.value(value: cities,
        child: MaterialApp(home: CityMapPage(city: city, onOpen: (_) {}))));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      int outlines() => tester.widget<MapContourLayer>(find.byType(MapContourLayer)).polygons.length;
      final asked = squares.length, drawn = outlines();
      expect(drawn, asked);
      final finger = await tester.startGesture(const Offset(195, 600));
      for (var i = 0; i < 20; i++) {
        await finger.moveBy(const Offset(0, -25));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(squares.length, greaterThan(asked), reason: 'no waiting for the end');
      await tester.pump(const Duration(milliseconds: 200));
      // Every square of the new surroundings is already drawn.
      final camera = tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!.camera;
      final shown = tester.widget<MapContourLayer>(find.byType(MapContourLayer)).polygons
          .map((it) => it.hitValue).toSet();
      final bounds = camera.visibleBounds;
      for (final corner in [bounds.northWest, bounds.northEast, bounds.southWest, bounds.southEast]) {
        final tile = MapTile.at(15, corner.longitude, corner.latitude);
        expect(shown, contains('${tile.x}-${tile.y}'));
      }
      expect(find.text('Загружаем объекты…'), findsNothing);
      await finger.up();
      await tester.pumpAndSettle();
      final after = squares.length;
      await tester.dragFrom(const Offset(195, 200), const Offset(0, 480));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(squares.toSet(), hasLength(squares.length), reason: 'nothing twice');
      expect(squares.length, lessThanOrEqualTo(after + 3));
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((request) async {
      if (request.url.path != '/v1/map/features') return http.Response('', 404);
      squares.add(request.url.query);
      final box = request.url.queryParameters['bbox']!.split(',').map(double.parse).toList();
      final x = (box[0] + box[2]) / 2, y = (box[1] + box[3]) / 2;
      final tile = MapTile.at(15, x, y);
      return http.Response(json.encode({'features': [{
        'type': 'Feature', 'id': '${tile.x}-${tile.y}',
        'properties': {'name': 'House', 'has_info': true, 'has_meaningful_info': true},
        'geometry': {'type': 'Polygon', 'coordinates': [[
          [x, y], [x + .0002, y], [x + .0002, y + .0002], [x, y]]]},
      }]}), 200);
    }));
  });
}
