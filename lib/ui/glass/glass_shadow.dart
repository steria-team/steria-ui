import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Drop shadow that is cut out under the pane, so it does not show through.
///
/// Blurring and cutting are done once per shape. After that a frame only
/// stretches the ready picture, which scrolling needs to stay smooth.
class GlassShadowPainter extends CustomPainter {
  const GlassShadowPainter({
    required this.radius,
    required this.color,
    required this.pixelRatio,
  });

  final double radius;
  final Color color;
  final double pixelRatio;

  static const _sigma = 12.0;
  static const _offset = Offset(0, 8);

  /// How far from an edge the blur is still visible.
  static const _reach = 3 * _sigma;

  /// Room around the pane for the blur and the offset.
  static const _margin = 48.0;

  static const _maxCached = 24;
  static final _cache = <(int, int, double, double), ui.Image>{};

  /// How many shadows were rendered since the start.
  @visibleForTesting
  static int renders = 0;

  /// A white shadow for a pane of the given size in physical pixels.
  static ui.Image _shadow(int width, int height, double radius, double ratio) {
    final key = (width, height, radius, ratio);
    // Put back at the end, so the first entry is the one unused the longest.
    var image = _cache.remove(key);
    if (image == null) {
      renders++;
      if (_cache.length >= _maxCached) {
        _cache.remove(_cache.keys.first)!.dispose();
      }
      final margin = (_margin * ratio).round();
      final rect = Rect.fromLTWH(
        margin.toDouble(),
        margin.toDouble(),
        width.toDouble(),
        height.toDouble(),
      );
      final shape = RRect.fromRectAndRadius(
        rect,
        Radius.circular(radius * ratio),
      );
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..clipPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addRect(rect.inflate(margin.toDouble()))
            ..addRRect(shape),
        )
        ..drawRRect(
          shape.shift(_offset * ratio),
          Paint()
            ..color = const Color(0xFFFFFFFF)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, _sigma * ratio),
        );
      final picture = recorder.endRecording();
      image = picture.toImageSync(width + 2 * margin, height + 2 * margin);
      picture.dispose();
    }
    return _cache[key] = image;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final width = (size.width * pixelRatio).round();
    final height = (size.height * pixelRatio).round();
    // The middle of a wide shadow is the same all along, so it is stretched.
    final side = ((radius + _reach) * pixelRatio).ceil();
    final image = _shadow(
      math.min(width, 2 * side + 1),
      height,
      radius,
      pixelRatio,
    );
    final margin = (_margin * pixelRatio).round();
    final paint = Paint()
      ..filterQuality = FilterQuality.low
      ..colorFilter = ColorFilter.mode(color, BlendMode.srcIn);
    // The pane may end between two pixels; the shadow follows it exactly.
    canvas
      ..save()
      ..scale(size.width / width, size.height / height);
    final target = Rect.fromLTRB(
      -margin.toDouble(),
      -margin.toDouble(),
      (width + margin).toDouble(),
      (height + margin).toDouble(),
    );
    if (width > 2 * side + 1) {
      canvas.drawImageNine(
        image,
        Rect.fromLTWH(
          (margin + side).toDouble(),
          margin.toDouble(),
          1,
          height.toDouble(),
        ),
        target,
        paint,
      );
    } else {
      canvas.drawImage(image, target.topLeft, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(GlassShadowPainter old) =>
      old.radius != radius ||
      old.color != color ||
      old.pixelRatio != pixelRatio;
}
