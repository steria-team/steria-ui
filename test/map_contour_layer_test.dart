import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:steriaf/ui/widgets/map_contour_layer.dart';

const _center = LatLng(55.75, 37.62);

Polygon<String> _house(double dLat, double dLon, {bool courtyard = false, double size = .0004}) {
  List<LatLng> square(double half) => [
    LatLng(_center.latitude + dLat - half, _center.longitude + dLon - half),
    LatLng(_center.latitude + dLat - half, _center.longitude + dLon + half),
    LatLng(_center.latitude + dLat + half, _center.longitude + dLon + half),
    LatLng(_center.latitude + dLat + half, _center.longitude + dLon - half),
  ];
  return Polygon<String>(points: square(size), holePointsList: [if (courtyard) square(size / 2)],
    color: const Color(0x80ff0000), borderColor: Colors.black, borderStrokeWidth: 2);
}

void main() {
  MapCamera camera({double zoom = 17, LatLng center = _center}) => MapCamera(
    crs: const Epsg3857(), center: center, zoom: zoom, rotation: 0,
    nonRotatedSize: const Size(390, 844));

  MapContourPieces draw(List<Polygon<String>> polygons, MapCamera camera, {double ratio = 2}) =>
      MapContourPieces(polygons, camera.crs, camera.zoom, ratio)..prepare(camera);

  testWidgets('walls are tinted, the courtyard stays empty, also across pieces', (tester) async {
    final view = camera();
    final pieces = draw([_house(0, 0, courtyard: true, size: .001)], view);
    addTearDown(pieces.dispose);
    final bytes = {
      for (final MapEntry(:key, :value) in pieces.images.entries)
        key: (await tester.runAsync(value.toByteData))!,
    };
    expect(bytes.length, greaterThan(1));
    int alpha(double dLat, double dLon) {
      final at = view.latLngToScreenOffset(LatLng(_center.latitude + dLat, _center.longitude + dLon));
      final cell = bytes.keys.singleWhere((it) => pieces.target(it, view).contains(at));
      final pixel = (at - pieces.target(cell, view).topLeft) * 2;
      return bytes[cell]!.getUint8((pixel.dy.floor() * 512 + pixel.dx.floor()) * 4 + 3);
    }
    expect(alpha(0, 0), 0);
    for (final side in [-.00075, .00075]) {
      expect(alpha(side, 0), closeTo(128, 2));
      expect(alpha(0, side), closeTo(128, 2));
    }
  });

  testWidgets('pieces meet without a gap, on whole pixels', (tester) async {
    for (final ratio in [1.0, 2.0, 2.625, 3.0]) {
      final pieces = draw([_house(0, 0, size: .003)], camera(), ratio: ratio);
      final moved = camera(center: const LatLng(55.75013, 37.62017));
      for (final (x, y) in pieces.images.keys) {
        final target = pieces.target((x, y), moved);
        expect(target.left * ratio, closeTo((target.left * ratio).roundToDouble(), 1e-6));
        if (!pieces.images.containsKey((x + 1, y))) continue;
        expect(pieces.target((x + 1, y), moved).left, closeTo(target.right, 1e-6));
        final zoomed = camera(zoom: 17.4);
        expect(pieces.target((x + 1, y), zoomed).left, closeTo(pieces.target((x, y), zoomed).right, 1e-6));
      }
      pieces.dispose();
    }
    final empty = draw([], camera());
    expect(empty.images, isEmpty);
    empty.dispose();
  });

  testWidgets('other outlines leave ready pieces alone, far pieces are let go', (tester) async {
    final here = _house(0, 0), ahead = _house(.02, 0);
    final pieces = draw([here], camera());
    final before = Map.of(pieces.images), renders = MapContourLayer.renders;
    pieces..replace([ahead, here])..prepare(camera());
    expect(MapContourLayer.renders, renders);
    expect(pieces.images, before);
    pieces
      ..replace([ahead, _house(0, 0, size: .0005)])
      ..prepare(camera());
    expect(MapContourLayer.renders, greaterThan(renders));
    pieces.prepare(camera(center: const LatLng(55.77, 37.62)));
    expect(pieces.images.keys.toSet().intersection(before.keys.toSet()), isEmpty);
    expect(pieces.images, isNotEmpty);
    pieces.dispose();
  });

  testWidgets('moving the map draws no outline again, a settled zoom draws them once', (tester) async {
    final controller = MapController();
    final houses = [for (var i = -3; i < 4; i++) _house(i * .0009, i * .0005)];
    late StateSetter update;
    var shown = houses;
    await tester.pumpWidget(MaterialApp(home: StatefulBuilder(builder: (context, setState) {
      update = setState;
      return FlutterMap(mapController: controller,
        options: const MapOptions(initialCenter: _center, initialZoom: 16),
        children: [MapContourLayer(polygons: shown)]);
    })));
    final first = MapContourLayer.renders;
    for (var i = 1; i <= 20; i++) {
      controller.move(LatLng(_center.latitude + i * .00002, _center.longitude), 16);
      await tester.pump(const Duration(milliseconds: 16));
    }
    update(() {});
    await tester.pump();
    expect(MapContourLayer.renders, first);
    for (var i = 1; i <= 10; i++) {
      controller.move(_center, 16 + i * .05);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(MapContourLayer.renders, first, reason: 'scaled while the fingers move');
    await tester.pump(const Duration(milliseconds: 130));
    final settled = MapContourLayer.renders;
    expect(settled, greaterThan(first));
    await tester.pump(const Duration(seconds: 1));
    expect(MapContourLayer.renders, settled);
    update(() => shown = houses.take(2).toList());
    await tester.pump();
    expect(MapContourLayer.renders, greaterThan(settled));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
}
