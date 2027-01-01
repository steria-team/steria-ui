import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

/// Draws the building outlines of the map as ready pictures.
///
/// Hundreds of translucent outlines cost more than everything else on the
/// screen if they are drawn in every frame, also while only a sheet above the
/// map moves. So they are drawn once, in square pieces: a frame of a moving
/// map only shifts (or, until the zoom settles, scales) the pieces and draws
/// those that have just come in at the edge. Outlines loaded elsewhere do not
/// touch the ready pieces.
/// Drawing only: taps are resolved from the exact geometry.
class MapContourLayer extends StatefulWidget {
  const MapContourLayer({super.key, required this.polygons});

  /// Pass the same list, or at least the same objects, for what is unchanged.
  final List<Polygon<String>> polygons;

  /// How many pieces were drawn since the start.
  @visibleForTesting
  static int renders = 0;

  @override
  State<MapContourLayer> createState() => _MapContourLayerState();
}

class _MapContourLayerState extends State<MapContourLayer> {
  /// Until the zoom settles, pieces of the old one are scaled this much.
  static const _maxScale = 1.8, _minScale = .55;
  static const _zoomSettle = Duration(milliseconds: 120);

  MapContourPieces? _pieces;
  Timer? _settle;
  double? _settlingZoom;

  @override
  void didUpdateWidget(MapContourLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.polygons, widget.polygons)) _pieces?.replace(widget.polygons);
  }

  @override
  void dispose() {
    _settle?.cancel();
    _pieces?.dispose();
    super.dispose();
  }

  void _waitForZoom(double zoom) {
    if (_settlingZoom == zoom) return;
    _settlingZoom = zoom;
    _settle?.cancel();
    _settle = Timer(_zoomSettle, () => setState(_restart));
  }

  void _restart() {
    _settle?.cancel();
    _settlingZoom = null;
    _pieces?.dispose();
    _pieces = null;
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    if (_pieces case final old?) {
      final scale = camera.getZoomScale(camera.zoom, old.zoom);
      if (old.ratio != ratio || scale > _maxScale || scale < _minScale) {
        _restart();
      } else if (camera.zoom != old.zoom) {
        _waitForZoom(camera.zoom);
      }
    }
    final pieces = _pieces ??= MapContourPieces(widget.polygons, camera.crs, camera.zoom, ratio);
    pieces.prepare(camera);
    return MobileLayerTransformer(child: CustomPaint(
      size: camera.size, painter: _ContourPainter(pieces, pieces.revision, camera),
    ));
  }
}

typedef _Cell = (int, int);

/// The outlines at [zoom], cut into squares of the world in map pixels.
class MapContourPieces {
  MapContourPieces(List<Polygon<String>> polygons, this.crs, this.zoom, this.ratio) {
    _sort(polygons);
  }

  final Crs crs;
  final double zoom, ratio;

  /// A whole number of screen pixels, so neighbours meet without a seam.
  late final double size = (256 * ratio).roundToDouble() / ratio;

  /// Pieces this close to the screen are drawn, and kept up to [_kept].
  static const _margin = 48.0, _kept = 256.0;

  var _content = <_Cell, List<Polygon<String>>>{};
  final _images = <_Cell, ui.Image>{};

  /// Grows with every change of the pieces.
  int revision = 0;

  @visibleForTesting
  Map<(int, int), ui.Image> get images => _images;

  Rect _bounds(Polygon<String> polygon) {
    final box = polygon.boundingBox, scale = crs.scale(zoom);
    final (west, north) = crs.latLngToXY(box.northWest, scale);
    final (east, south) = crs.latLngToXY(box.southEast, scale);
    return Rect.fromLTRB(west, north, east, south).inflate(polygon.borderStrokeWidth);
  }

  void _sort(List<Polygon<String>> polygons) {
    _content = {};
    for (final polygon in polygons) {
      if (polygon.points.length < 3) continue;
      for (final cell in _cells(_bounds(polygon))) {
        (_content[cell] ??= []).add(polygon);
      }
    }
  }

  Iterable<_Cell> _cells(Rect rect) sync* {
    final right = (rect.right / size).floor(), bottom = (rect.bottom / size).floor();
    for (var y = (rect.top / size).floor(); y <= bottom; y++) {
      for (var x = (rect.left / size).floor(); x <= right; x++) {
        yield (x, y);
      }
    }
  }

  /// Keeps the pieces in which every outline is the same object as before.
  void replace(List<Polygon<String>> polygons) {
    final old = _content;
    _sort(polygons);
    _drop((cell) => !listEquals(old[cell], _content[cell]));
  }

  void _drop(bool Function(_Cell cell) test) {
    final gone = <ui.Image>[];
    _images.removeWhere((cell, image) {
      if (!test(cell)) return false;
      gone.add(image);
      return true;
    });
    if (gone.isEmpty) return;
    revision++;
    _release(gone);
  }

  static void _release(Iterable<ui.Image> images) {
    // The last frame may still show them.
    final gone = images.toList();
    if (gone.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final image in gone) {
        image.dispose();
      }
    });
  }

  /// Draws what [camera] needs and is not ready yet.
  void prepare(MapCamera camera) {
    final scale = camera.getZoomScale(zoom, camera.zoom);
    final screen = camera.pixelOrigin & camera.size;
    final view = Rect.fromLTRB(screen.left * scale, screen.top * scale,
        screen.right * scale, screen.bottom * scale);
    final near = view.inflate(_kept);
    _drop((cell) => !_rect(cell).overlaps(near));
    for (final cell in _cells(view.inflate(_margin))) {
      if (_images.containsKey(cell)) continue;
      if (_content[cell] case final polygons?) {
        _images[cell] = _draw(cell, polygons);
        revision++;
      }
    }
  }

  Rect _rect(_Cell cell) => Rect.fromLTWH(cell.$1 * size, cell.$2 * size, size, size);

  ui.Image _draw(_Cell cell, List<Polygon<String>> polygons) {
    MapContourLayer.renders++;
    final origin = _rect(cell).topLeft;
    final scale = crs.scale(zoom);
    List<Offset> points(List<LatLng> ring) => [for (final point in ring)
      if (crs.latLngToXY(point, scale) case (final x, final y))
        Offset(x - origin.dx, y - origin.dy)];
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(ratio);
    for (final polygon in polygons) {
      final path = Path()
        ..fillType = PathFillType.evenOdd
        ..addPolygon(points(polygon.points), true);
      for (final hole in polygon.holePointsList ?? const <List<LatLng>>[]) {
        if (hole.length >= 3) path.addPolygon(points(hole), true);
      }
      if (polygon.color case final fill?) canvas.drawPath(path, Paint()..color = fill);
      if (polygon.borderStrokeWidth > 0) {
        canvas.drawPath(path, Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = polygon.borderStrokeWidth
          ..color = polygon.borderColor);
      }
    }
    final recording = recorder.endRecording();
    final side = math.max(1, (size * ratio).round());
    final image = recording.toImageSync(side, side);
    recording.dispose();
    return image;
  }

  /// Where a piece is on the screen. At its own zoom it lies exactly on the
  /// pixels of the screen, otherwise every thin outline would be smeared over
  /// two of them.
  Rect target((int, int) cell, MapCamera camera) {
    final scale = camera.getZoomScale(camera.zoom, zoom);
    final rect = _rect(cell), origin = camera.pixelOrigin;
    if (scale == 1) {
      double snap(double value) => (value * ratio).roundToDouble() / ratio;
      return Offset(snap(rect.left - origin.dx), snap(rect.top - origin.dy)) & rect.size;
    }
    return Rect.fromLTRB(rect.left * scale - origin.dx, rect.top * scale - origin.dy,
        rect.right * scale - origin.dx, rect.bottom * scale - origin.dy);
  }

  void dispose() {
    _release(_images.values);
    _images.clear();
  }
}

class _ContourPainter extends CustomPainter {
  _ContourPainter(this.pieces, this.revision, this.camera);
  final MapContourPieces pieces;
  final int revision;
  final MapCamera camera;

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Offset.zero & size;
    final paint = Paint()
      ..filterQuality = FilterQuality.low
      // Smoothed edges of neighbours would show as a thin line.
      ..isAntiAlias = false;
    for (final MapEntry(key: cell, value: image) in pieces._images.entries) {
      final target = pieces.target(cell, camera);
      if (!target.overlaps(screen)) continue;
      canvas.drawImageRect(image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()), target, paint);
    }
  }

  @override
  bool shouldRepaint(_ContourPainter old) =>
      old.pieces != pieces || old.revision != revision || old.camera != camera;
}
