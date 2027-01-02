import 'package:flutter/material.dart';

/// Small schematic silhouettes, independent of the illustrated building cards.
enum MapHomeArt {
  house,
  palace,
  theatre,
  dome,
  spire,
  cathedral,
  tower,
  temple,
  airport,
}

class MapHomeDrawing extends StatelessWidget {
  const MapHomeDrawing(this.art, {super.key});

  final MapHomeArt art;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size(54, 44), painter: _DrawingPainter(art));
}

class _DrawingPainter extends CustomPainter {
  const _DrawingPainter(this.art);
  final MapHomeArt art;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 64, size.height / 52);
    final brush = Paint();
    const ivory = 0xfffff3d6,
        shadow = 0xff355566,
        gold = 0xffe6a83e,
        roof = 0xff467b7c,
        wheat = 0xffe5bf87,
        brick = 0xffb55239;
    void box(double x, double y, double w, double h, int color) =>
        canvas.drawRect(Rect.fromLTWH(x, y, w, h), brush..color = Color(color));
    void triangle(double x, double y, double width, double h, int color) =>
        canvas.drawPath(
          Path()
            ..moveTo(x, y)
            ..relativeLineTo(width / 2, -h)
            ..relativeLineTo(width / 2, h)
            ..close(),
          brush..color = Color(color),
        );
    void windows(double start, double y, int count, double dx, double h) {
      for (var i = 0; i < count; i++) {
        box(start + i * dx, y, 3, h, shadow);
      }
    }

    canvas.drawOval(
      const Rect.fromLTWH(3, 44, 58, 6),
      brush..color = const Color(0x42554538),
    );
    switch (art) {
      case MapHomeArt.airport:
        // Terminal and control tower: a map symbol, never a building photo.
        box(5, 31, 54, 14, 0xff91b8c4);
        box(8, 34, 48, 8, ivory);
        windows(11, 34, 7, 6, 8);
        box(28, 15, 9, 17, 0xff91b8c4);
        box(24, 11, 17, 8, shadow);
        box(26, 12, 13, 5, 0xffb9deea);
        box(31, 2, 2, 9, shadow);
        box(3, 29, 58, 3, roof);
        box(3, 44, 58, 3, shadow);
      case MapHomeArt.tower:
        box(31, 1, 2, 14, shadow);
        for (final (x, y) in [(24.0, 10.0), (19.0, 21.0), (14.0, 32.0)]) {
          box(x, y, 64 - 2 * x, 46 - y, 0xffb58d67);
          box(x, y, 32 - x, 46 - y, wheat);
          for (double dx = x + 2; dx < 61 - x; dx += 5) {
            box(dx, y + 2, 2, 44 - y, ivory);
          }
        }
        box(11, 45, 42, 3, shadow);
      case MapHomeArt.temple:
        box(10, 27, 44, 19, wheat);
        windows(14, 33, 6, 6.5, 12);
        triangle(2, 32, 60, 22, gold);
        triangle(5, 30, 54, 18, brick);
        triangle(12, 22, 40, 17, gold);
        triangle(16, 21, 32, 13, roof);
        box(31, 1, 2, 10, gold);
        box(7, 44, 50, 3, gold);
      case MapHomeArt.cathedral:
        box(8, 30, 48, 16, brick);
        for (final (x, y, c) in [
          (15.0, 15.0, roof),
          (49.0, 15.0, brick),
          (32.0, 5.0, gold),
        ]) {
          box(x - 7, y + 15, 14, 30 - y, 0xffe59b60);
          box(x - 1, y - 4, 2, 6, gold);
          canvas.drawPath(
            Path()
              ..moveTo(x, y)
              ..relativeCubicTo(-2, 6, -14, 10, -6, 16)
              ..relativeLineTo(12, 0)
              ..relativeCubicTo(8, -6, -4, -10, -6, -16)
              ..close(),
            brush..color = Color(c),
          );
          box(x - 8, y + 16, 16, 2, ivory);
          windows(x - 4, y + 20, 2, 5, 6);
        }
        box(6, 44, 52, 3, ivory);
      case MapHomeArt.theatre:
      case MapHomeArt.dome:
        if (art == MapHomeArt.dome) {
          box(31, 0, 2, 12, 0xff99692a);
          canvas.drawCircle(
            const Offset(32, 19),
            13,
            brush..color = Color(gold),
          );
          canvas.drawCircle(
            const Offset(28, 13),
            4,
            brush..color = const Color(0xffffd88c),
          );
          box(18, 17, 28, 11, wheat);
          windows(21, 18, 5, 5, 6);
        }
        box(5, 28, 54, 17, shadow);
        for (var i = 0; i < 8; i++) {
          box(6 + i * 6.8, 28, 3.7, 16, ivory);
        }
        triangle(2, 30, 60, art == MapHomeArt.dome ? 10 : 16, wheat);
        triangle(8, 28, 48, art == MapHomeArt.dome ? 6 : 11, roof);
        box(3, 43, 58, 4, wheat);
      case MapHomeArt.palace:
      case MapHomeArt.spire:
      case MapHomeArt.house:
        final spire = art == MapHomeArt.spire;
        final simple = art == MapHomeArt.house;
        final left = simple ? 12.0 : 3.0;
        final wall = spire
            ? wheat
            : simple
            ? 0xffd49a75
            : 0xff75b9ac;
        box(left, 22, 64 - 2 * left, 23, wall);
        box(left - 1, 20, 66 - 2 * left, 4, roof);
        for (final y in [26.0, 36.0]) {
          windows(left + 3, y, simple ? 6 : 9, 6, 6);
          box(left, y + 6, 64 - 2 * left, 1.7, ivory);
        }
        if (spire) {
          box(31, 0, 2, 17, gold);
          box(27, 12, 10, 11, wheat);
          triangle(25, 13, 14, 6, roof);
        }
        triangle(19, 24, 26, 9, ivory);
        box(21, 24, 22, 20, wall);
        windows(24, 27, 3, 6.5, 15);
        for (var i = 0; i < 4; i++) {
          box(21 + i * 6.5, 25, 2, 18, ivory);
        }
        box(left - 1, 44, 66 - 2 * left, 2.5, roof);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DrawingPainter oldDelegate) => oldDelegate.art != art;
}
