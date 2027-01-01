import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

/// Draws the building outlines of the map as one ready picture.
///
/// Hundreds of translucent outlines cost more than everything else on the
/// screen if they are drawn in every frame, also while only a sheet above the
/// map moves. So they are drawn once per loaded list and zoom; a frame of a
/// moving map only shifts (or, until the zoom settles, scales) the picture.
/// Drawing only: taps are resolved from the exact geometry.
class MapContourLayer extends StatefulWidget {
  const MapContourLayer({super.key, required this.polygons});

  /// Pass the same list while nothing changed: a new one is drawn anew.
  final List<Polygon<String>> polygons;

  /// How many pictures were drawn since the start.
  @visibleForTesting
  static int renders = 0;

  @override
  State<MapContourLayer> createState() => _MapContourLayerState();
}

class _MapContourLayerState extends State<MapContourLayer> {
  /// Ready outlines outside the viewport, so a short move needs no drawing.
  static const _margin = 128.0;
  /// Enough for a phone at 3x; the limit of older GPUs.
  static const _maxPixels = 4096.0;
  static const _maxScale = 1.8;
  static const _zoomSettle = Duration(milliseconds: 120);

  MapContourPicture? _picture;
  Timer? _settle;
  double? _settlingZoom;

  @override
  void didUpdateWidget(MapContourLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.polygons, widget.polygons)) _retire();
  }

  @override
  void dispose() {
    _settle?.cancel();
    _retire();
    super.dispose();
  }

  void _retire() {
    final old = _picture;
    _picture = null;
    // The last frame may still show it.
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  void _waitForZoom(double zoom) {
    if (_settlingZoom == zoom) return;
    _settlingZoom = zoom;
    _settle?.cancel();
    _settle = Timer(_zoomSettle, () => setState(_retire));
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    if (_picture case final old?) {
      final scale = camera.getZoomScale(camera.zoom, old.zoom);
      if (old.ratio != ratio || scale > _maxScale || !old.covers(camera, scale)) {
        _retire();
      } else if (camera.zoom != old.zoom) {
        _waitForZoom(camera.zoom);
      }
    }
    if (_picture == null) {
      _settle?.cancel();
      _settlingZoom = null;
      _picture = MapContourPicture.draw(widget.polygons, camera, ratio,
          margin: _margin, maxPixels: _maxPixels);
    }
    return MobileLayerTransformer(child: CustomPaint(
      size: camera.size, painter: _ContourPainter(_picture!, camera),
    ));
  }
}

/// The outlines inside [area], in map pixels of [zoom].
class MapContourPicture {
  MapContourPicture._(this.zoom, this.ratio, this.area, this._content, this.image);

  factory MapContourPicture.draw(List<Polygon<String>> polygons, MapCamera camera,
      double ratio, {required double margin, required double maxPixels}) {
    final zoom = camera.zoom;
    final origin = camera.pixelOrigin;
    final scale = camera.crs.scale(zoom);
    List<Offset> points(List<LatLng> ring) => [for (final point in ring)
      if (camera.crs.latLngToXY(point, scale) case (final x, final y))
        Offset(x - origin.dx, y - origin.dy)];
    final shapes = <(Path, Rect, Polygon<String>)>[];
    Rect? content;
    for (final polygon in polygons) {
      if (polygon.points.length < 3) continue;
      final path = Path()
        ..fillType = PathFillType.evenOdd
        ..addPolygon(points(polygon.points), true);
      for (final hole in polygon.holePointsList ?? const <List<LatLng>>[]) {
        if (hole.length >= 3) path.addPolygon(points(hole), true);
      }
      final bounds = path.getBounds().inflate(polygon.borderStrokeWidth);
      shapes.add((path, bounds, polygon));
      content = content?.expandToInclude(bounds) ?? bounds;
    }
    final view = Offset.zero & camera.size;
    final wanted = content?.intersect(view.inflate(margin));
    if (wanted == null || wanted.width <= 0 || wanted.height <= 0) {
      return MapContourPicture._(zoom, ratio, Rect.zero, content?.shift(origin) ?? Rect.zero, null);
    }
    MapContourLayer.renders++;
    final sharpness = math.min(ratio, maxPixels / math.max(wanted.width, wanted.height));
    final width = (wanted.width * sharpness).ceil();
    final height = (wanted.height * sharpness).ceil();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(sharpness)
      ..translate(-wanted.left, -wanted.top);
    for (final (path, bounds, polygon) in shapes) {
      if (!bounds.overlaps(wanted)) continue;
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
    final image = recording.toImageSync(width, height);
    recording.dispose();
    final area = Rect.fromLTWH(wanted.left, wanted.top, width / sharpness, height / sharpness);
    return MapContourPicture._(zoom, ratio, area.shift(origin), content!.shift(origin), image);
  }

  final double zoom, ratio;
  /// What is drawn, and everything there is to draw, in world pixels.
  final Rect area, _content;
  final ui.Image? image;

  static Rect _scaled(Rect rect, double scale) => Rect.fromLTRB(
      rect.left * scale, rect.top * scale, rect.right * scale, rect.bottom * scale);

  Rect target(MapCamera camera, double scale) => _scaled(area, scale).shift(-camera.pixelOrigin);

  /// At its own zoom the picture lies exactly on the pixels of the screen,
  /// otherwise every thin outline would be smeared over two of them.
  Rect sharpTarget(MapCamera camera) {
    final scale = camera.getZoomScale(camera.zoom, zoom);
    final exact = target(camera, scale);
    if (scale != 1) return exact;
    double snap(double value) => (value * ratio).roundToDouble() / ratio;
    return Offset(snap(exact.left), snap(exact.top)) & exact.size;
  }

  /// No outline of the viewport is missing in the picture.
  bool covers(MapCamera camera, double scale) {
    final needed = _scaled(_content, scale).shift(-camera.pixelOrigin)
        .intersect(Offset.zero & camera.size);
    if (needed.width <= 0 || needed.height <= 0) return true;
    final ready = target(camera, scale).inflate(.5);
    return ready.left <= needed.left && ready.top <= needed.top &&
        ready.right >= needed.right && ready.bottom >= needed.bottom;
  }

  void dispose() => image?.dispose();
}

class _ContourPainter extends CustomPainter {
  _ContourPainter(this.picture, this.camera);
  final MapContourPicture picture;
  final MapCamera camera;

  @override
  void paint(Canvas canvas, Size size) {
    final image = picture.image;
    if (image == null) return;
    canvas.drawImageRect(image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      picture.sharpTarget(camera),
      Paint()..filterQuality = FilterQuality.low);
  }

  @override
  bool shouldRepaint(_ContourPainter old) => old.picture != picture || old.camera != camera;
}
