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

  MapContourPicture draw(List<Polygon<String>> polygons, MapCamera camera, {double ratio = 2, double maxPixels = 4096}) =>
      MapContourPicture.draw(polygons, camera, ratio, margin: 128, maxPixels: maxPixels);

  testWidgets('walls are tinted, the courtyard stays empty', (tester) async {
    final picture = draw([_house(0, 0, courtyard: true)], camera());
    addTearDown(picture.dispose);
    final image = picture.image!;
    final bytes = (await tester.runAsync(image.toByteData))!;
    int alpha(double x, double y) =>
        bytes.getUint8((((y * image.height).floor()) * image.width + (x * image.width).floor()) * 4 + 3);
    expect(alpha(.5, .5), 0);
    expect(alpha(.15, .5), closeTo(128, 2));
  });

  test('a picture is at the exact place, on whole pixels, and says when it is not enough', () {
    final start = camera();
    final picture = draw([_house(0, 0), _house(.02, 0), _house(0, .05)], start);
    addTearDown(picture.dispose);
    expect(picture.covers(start, 1), isTrue);
    // Another house is further away than the prepared margin.
    expect(picture.covers(camera(center: const LatLng(55.75, 37.665)), 1), isFalse);
    final moved = camera(center: const LatLng(55.75013, 37.62017));
    final target = picture.sharpTarget(moved);
    expect(target.left * 2, closeTo((target.left * 2).roundToDouble(), 1e-6));
    expect((target.topLeft - picture.target(moved, 1).topLeft).distance, lessThan(.4));
    expect(target.width * 2, closeTo(picture.image!.width, 1e-6));
    final zoomed = picture.sharpTarget(camera(zoom: 18));
    expect(zoomed.width, closeTo(target.width * 2, .001));
  });

  test('a huge screen gets a smaller picture, an empty list none', () {
    final picture = draw([for (var i = -4; i < 5; i++) _house(i * .001, i * .001)], camera(), ratio: 3, maxPixels: 600);
    addTearDown(picture.dispose);
    expect(picture.image!.width, lessThanOrEqualTo(600));
    expect(picture.image!.height, lessThanOrEqualTo(600));
    final empty = draw([], camera());
    expect(empty.image, isNull);
    expect(empty.covers(camera(zoom: 12), .5), isTrue);
    empty.dispose();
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
    expect(MapContourLayer.renders, first + 1);
    await tester.pump(const Duration(seconds: 1));
    expect(MapContourLayer.renders, first + 1);
    update(() => shown = houses.take(2).toList());
    await tester.pump();
    expect(MapContourLayer.renders, first + 2);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
}
