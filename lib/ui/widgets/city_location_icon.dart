import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

class CityLocationIcon extends StatelessWidget {
  const CityLocationIcon(this.cityId, {super.key, this.size = 91});

  final String cityId;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(size, size * 52 / 64),
    painter: _CityPainter(cityId),
  );
}

class _CityPainter extends CustomPainter {
  const _CityPainter(this.cityId);

  final String cityId;

  @override
  void paint(Canvas canvas, Size size) {
    final art = _CityArt(canvas);
    final draw = switch (cityId) {
      'spb' => art.petersburg,
      'samui' => art.samui,
      'msk' => art.moscow,
      'bangkok' => art.bangkok,
      'nyc' => art.newYork,
      _ => null,
    };
    if (draw == null) return;
    final scale = math.min(size.width / 64, size.height / 52);
    canvas.save();
    canvas.translate(
      (size.width - 64 * scale) / 2,
      (size.height - 52 * scale) / 2,
    );
    canvas.scale(scale);
    if (scale >= 1) {
      canvas.save();
      canvas.translate(0, 2 / scale);
      canvas.saveLayer(
        const Rect.fromLTWH(0, 0, 64, 52),
        Paint()
          ..colorFilter = const ColorFilter.mode(
            Color(0x39172f47),
            BlendMode.srcIn,
          )
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: 1.8 / scale,
            sigmaY: 1.8 / scale,
          ),
      );
      draw();
      canvas.restore();
      canvas.restore();
    }
    draw();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CityPainter oldDelegate) => cityId != oldDelegate.cityId;
}

class _CityArt {
  _CityArt(this.canvas);
  final Canvas canvas;
  final _fill = Paint();
  final _stroke = Paint()..style = PaintingStyle.stroke;

  void fill(Path path, int color) =>
      canvas.drawPath(path, _fill..color = Color(color));

  void stroke(
    Path path,
    int color,
    double width, {
    StrokeCap cap = StrokeCap.butt,
  }) => canvas.drawPath(
    path,
    _stroke
      ..color = Color(color)
      ..strokeWidth = width
      ..strokeCap = cap,
  );

  void base({double inset = 2}) => stroke(
    Path()
      ..moveTo(inset, 47)
      ..lineTo(64 - inset, 47),
    0xfffaeedf,
    3,
  );

  void moscow() {
    canvas.drawRect(
      const Rect.fromLTWH(7, 26, 50, 20),
      _fill..color = const Color(0xffbb5339),
    );
    for (final (x, y, color) in const [
      (14.0, 8.0, 0xff418e85),
      (32.0, 0.0, 0xffe2a638),
      (50.0, 8.0, 0xff487cc3),
    ]) {
      canvas.save();
      canvas.translate(x, y);
      final tower = Path()
        ..moveTo(-7, 34)
        ..lineTo(-7, 20)
        ..lineTo(7, 20)
        ..lineTo(7, 34);
      fill(tower, 0xffe59b60);
      stroke(tower, 0xfffff1d3, 2);
      fill(
        Path()
          ..moveTo(0, 4)
          ..cubicTo(-3, 10, -14, 13, -6, 20)
          ..lineTo(6, 20)
          ..cubicTo(14, 13, 3, 10, 0, 4)
          ..close(),
        color,
      );
      stroke(
        Path()
          ..moveTo(0, 1)
          ..lineTo(0, 7)
          ..moveTo(-2, 3)
          ..lineTo(2, 3),
        0xffcf9131,
        1.5,
      );
      canvas.restore();
    }
    base(inset: 3);
  }

  void petersburg() {
    canvas.drawOval(
      const Rect.fromLTWH(1, 43, 62, 6),
      _fill..color = const Color(0x23544c42),
    );
    fill(
      Path()
        ..moveTo(19, 26)
        ..lineTo(19, 17)
        ..cubicTo(19, 2, 45, 2, 45, 17)
        ..lineTo(45, 26)
        ..close(),
      0xffe9a331,
    );
    fill(
      Path()
        ..moveTo(22, 17)
        ..quadraticBezierTo(24, 6, 32, 6)
        ..quadraticBezierTo(27, 9, 27, 17)
        ..close(),
      0xffffe79a,
    );
    final cross = Path()
      ..moveTo(30, 7)
      ..lineTo(30, 4)
      ..lineTo(34, 4)
      ..lineTo(34, 7)
      ..moveTo(32, 4)
      ..lineTo(32, .5)
      ..moveTo(30, 2)
      ..lineTo(34, 2);
    fill(cross, 0xff000000);
    stroke(cross, 0xffb7812d, 1.3);
    canvas.drawRect(
      const Rect.fromLTWH(18, 17, 28, 9),
      _fill..color = const Color(0xffc79769),
    );
    for (var i = 0; i < 6; i++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(20 + i * 4.3, 18, 2, 7),
          const Radius.circular(.85),
        ),
        _fill..color = const Color(0xff434e53),
      );
    }
    stroke(
      Path()
        ..moveTo(17, 17)
        ..lineTo(47, 17)
        ..moveTo(17, 25)
        ..lineTo(47, 25),
      0xfff3ddb4,
      1.7,
    );
    for (final x in const [7.0, 50.0]) {
      canvas.drawRect(
        Rect.fromLTWH(x, 18, 7, 11),
        _fill..color = const Color(0xffb29064),
      );
      fill(
        Path()
          ..moveTo(x - 1, 19)
          ..relativeQuadraticBezierTo(4, -10, 9, 0),
        0xffe8a02a,
      );
    }
    canvas.drawRect(
      const Rect.fromLTWH(4, 29, 56, 15),
      _fill..color = const Color(0xffc79769),
    );
    final pediment = Path()
      ..moveTo(3, 30)
      ..lineTo(32, 21)
      ..lineTo(61, 30)
      ..close();
    fill(pediment, 0xffcc8530);
    stroke(pediment, 0xfffff0ca, 2.6);
    canvas.drawRect(
      const Rect.fromLTWH(9, 30, 46, 13),
      _fill..color = const Color(0xff544b45),
    );
    for (var i = 0; i < 8; i++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(7 + i * 6.7, 30, 3.5, 13),
          const Radius.circular(.85),
        ),
        _fill..color = const Color(0xffc78b60),
      );
    }
    stroke(
      Path()
        ..moveTo(4, 30)
        ..lineTo(60, 30)
        ..moveTo(5, 43)
        ..lineTo(59, 43)
        ..moveTo(2, 46)
        ..lineTo(62, 46),
      0xfff5e6c9,
      2,
    );
  }

  void newYork() {
    stroke(
      Path()
        ..moveTo(32, 1)
        ..lineTo(32, 14),
      0xff596c85,
      1.9,
    );
    fill(
      Path()
        ..moveTo(27, 16)
        ..lineTo(27, 11)
        ..lineTo(29, 11)
        ..lineTo(29, 7)
        ..lineTo(35, 7)
        ..lineTo(35, 11)
        ..lineTo(37, 11)
        ..lineTo(37, 16)
        ..close(),
      0xffd7a265,
    );
    fill(
      Path()
        ..moveTo(13, 46)
        ..lineTo(13, 35)
        ..lineTo(18, 35)
        ..lineTo(18, 27)
        ..lineTo(22, 27)
        ..lineTo(22, 16)
        ..lineTo(25, 16)
        ..lineTo(25, 13)
        ..lineTo(39, 13)
        ..lineTo(39, 16)
        ..lineTo(42, 16)
        ..lineTo(42, 27)
        ..lineTo(46, 27)
        ..lineTo(46, 35)
        ..lineTo(51, 35)
        ..lineTo(51, 46)
        ..close(),
      0xffd5b181,
    );
    fill(
      Path()
        ..moveTo(24, 46)
        ..lineTo(24, 17)
        ..lineTo(28, 17)
        ..lineTo(28, 13)
        ..lineTo(36, 13)
        ..lineTo(36, 17)
        ..lineTo(40, 17)
        ..lineTo(40, 46)
        ..close(),
      0xfff3d6a4,
    );
    final windows = Path();
    for (final (x, y) in const [
      (16.0, 38.0),
      (21.0, 30.0),
      (26.0, 20.0),
      (30.0, 16.0),
    ]) {
      windows
        ..moveTo(x, y)
        ..lineTo(x, 45)
        ..moveTo(64 - x, y)
        ..lineTo(64 - x, 45);
    }
    stroke(windows, 0xff52657c, 2.25);
    fill(
      Path()
        ..addRect(const Rect.fromLTWH(4, 34, 8, 12))
        ..addRect(const Rect.fromLTWH(52, 32, 8, 14)),
      0xff548e9b,
    );
    stroke(
      Path()
        ..moveTo(7, 36)
        ..lineTo(7, 44)
        ..moveTo(9, 36)
        ..lineTo(9, 44)
        ..moveTo(55, 34)
        ..lineTo(55, 44)
        ..moveTo(57, 34)
        ..lineTo(57, 44),
      0xffeae6ce,
      1.4,
    );
    base();
  }

  void bangkok() {
    for (final (x, y, scale) in const [
      (11.0, 44.0, .59),
      (53.0, 44.0, .59),
      (32.0, 45.0, .98),
    ]) {
      canvas.save();
      canvas.translate(x, y);
      canvas.scale(scale);
      stroke(
        Path()
          ..moveTo(0, -46)
          ..lineTo(0, -37)
          ..moveTo(-1.7, -42)
          ..lineTo(1.7, -42),
        0xffc98525,
        1.55,
      );
      fill(
        Path()
          ..moveTo(-3, -30)
          ..quadraticBezierTo(-2, -39, 0, -40)
          ..quadraticBezierTo(2, -39, 3, -30)
          ..close(),
        0xffedab40,
      );
      fill(
        Path()
          ..moveTo(-4, -30)
          ..lineTo(4, -30)
          ..lineTo(5, -22)
          ..lineTo(7, -19)
          ..lineTo(7, -15)
          ..lineTo(10, -11)
          ..lineTo(10, -6)
          ..lineTo(12, -6)
          ..lineTo(12, 0)
          ..lineTo(-12, 0)
          ..lineTo(-12, -6)
          ..lineTo(-10, -6)
          ..lineTo(-10, -11)
          ..lineTo(-7, -15)
          ..lineTo(-7, -19)
          ..lineTo(-5, -22)
          ..close(),
        0xfff1dfb9,
      );
      stroke(
        Path()
          ..moveTo(-4, -27)
          ..lineTo(4, -27)
          ..moveTo(-5, -22)
          ..lineTo(5, -22)
          ..moveTo(-8, -15)
          ..lineTo(8, -15)
          ..moveTo(-11, -6)
          ..lineTo(11, -6),
        0xff398b85,
        2,
      );
      stroke(
        Path()
          ..moveTo(-5, -24)
          ..lineTo(5, -24)
          ..moveTo(-6, -18)
          ..lineTo(6, -18)
          ..moveTo(-9, -11)
          ..lineTo(9, -11)
          ..moveTo(-12, -3)
          ..lineTo(12, -3),
        0xffd16a45,
        1.7,
      );
      fill(
        Path()
          ..moveTo(-2, 0)
          ..lineTo(-2, -6)
          ..lineTo(0, -9)
          ..lineTo(2, -6)
          ..lineTo(2, 0)
          ..moveTo(-1.5, -17)
          ..lineTo(-1.5, -20)
          ..lineTo(0, -22)
          ..lineTo(1.5, -20)
          ..lineTo(1.5, -17),
        0xff435d68,
      );
      canvas.restore();
    }
    stroke(
      Path()
        ..moveTo(5, 44)
        ..lineTo(59, 44),
      0xffba5637,
      3,
    );
    base();
  }

  void samui() {
    fill(
      Path()
        ..moveTo(3, 46)
        ..lineTo(61, 46)
        ..lineTo(56, 40)
        ..lineTo(8, 40)
        ..close(),
      0xff3c8986,
    );
    fill(
      Path()
        ..moveTo(10, 43)
        ..lineTo(54, 43)
        ..lineTo(57, 37)
        ..lineTo(7, 37)
        ..close(),
      0xffc96c3d,
    );
    fill(
      Path()
        ..moveTo(9, 41)
        ..relativeQuadraticBezierTo(4, -6, 8, -2)
        ..relativeQuadraticBezierTo(3, -6, 8, -2)
        ..relativeQuadraticBezierTo(6, -7, 14, 0)
        ..relativeQuadraticBezierTo(5, -4, 8, 2)
        ..relativeQuadraticBezierTo(4, -4, 8, 2)
        ..close(),
      0xfff7bf56,
    );
    fill(
      Path()
        ..moveTo(32, .5)
        ..quadraticBezierTo(28, 5, 30, 7)
        ..cubicTo(27, 7, 25, 10, 26, 14)
        ..lineTo(29, 18)
        ..lineTo(35, 18)
        ..lineTo(38, 14)
        ..quadraticBezierTo(39, 7, 34, 7)
        ..quadraticBezierTo(36, 4, 32, .5)
        ..close(),
      0xffb97b25,
    );
    fill(
      Path()
        ..moveTo(27, 12)
        ..lineTo(37, 12)
        ..lineTo(37, 15)
        ..quadraticBezierTo(37, 17, 35, 18)
        ..lineTo(35, 20)
        ..cubicTo(46, 21, 42, 30, 47, 31)
        ..cubicTo(55, 33, 53, 38, 49, 38)
        ..lineTo(15, 38)
        ..cubicTo(9, 38, 9, 32, 17, 31)
        ..cubicTo(22, 30, 18, 21, 29, 20)
        ..lineTo(29, 18)
        ..quadraticBezierTo(27, 17, 27, 15)
        ..close(),
      0xfff1ac36,
    );
    fill(
      Path()
        ..moveTo(26, 21)
        ..quadraticBezierTo(31, 23, 36, 21)
        ..lineTo(27, 31)
        ..lineTo(22, 33)
        ..lineTo(25, 29)
        ..close(),
      0xffffd478,
    );
    fill(
      Path()
        ..moveTo(39, 22)
        ..quadraticBezierTo(36, 28, 27, 32)
        ..lineTo(18, 35)
        ..lineTo(36, 36)
        ..lineTo(45, 33)
        ..lineTo(40, 30)
        ..close(),
      0xffce8320,
    );
    stroke(
      Path()
        ..moveTo(39, 25)
        ..lineTo(40, 31)
        ..lineTo(30, 33)
        ..moveTo(25, 25)
        ..lineTo(22, 34),
      0xffffcf6a,
      3.1,
      cap: StrokeCap.round,
    );
    base();
  }
}
