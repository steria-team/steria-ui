import 'package:flutter/material.dart';

/// Original illustrations from the approved Steria mockups. Prefer the
/// catalogue's current icon, and never substitute a similar-looking species.
enum BirdArt {
  kingfisher,
  whiteThroated,
  myna,
  egret,
  bulbul;

  static BirdArt? forSpecies(String scientific, [String? code]) =>
      switch (scientific.trim().toLowerCase()) {
        'alcedo atthis' => kingfisher,
        'halcyon smyrnensis' => whiteThroated,
        'acridotheres tristis' => myna,
        'egretta garzetta' => egret,
        'pycnonotus jocosus' => bulbul,
        '' => switch (code) {
          'comkin1' => kingfisher,
          'whtkin2' => whiteThroated,
          'commyn' => myna,
          'litegr' => egret,
          'rewbul' => bulbul,
          _ => null,
        },
        _ => null,
      };

  String? get shortName => switch (this) {
    kingfisher => 'Зимородок',
    myna => 'Майна',
    bulbul => 'Бюльбюль',
    _ => null,
  };
}

class BirdArtPainter extends CustomPainter {
  const BirdArtPainter(this.art);
  final BirdArt art;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 64, size.height / 64);
    void fill(Path p, int color) =>
        canvas.drawPath(p, Paint()..color = Color(color));
    void line(Path p, int color, double width, {bool round = false}) =>
        canvas.drawPath(
          p,
          Paint()
            ..color = Color(color)
            ..style = PaintingStyle.stroke
            ..strokeWidth = width
            ..strokeCap = round ? StrokeCap.round : StrokeCap.butt,
        );
    void dot(double x, double y, double radius, int color) =>
        canvas.drawCircle(Offset(x, y), radius, Paint()..color = Color(color));
    if (art == BirdArt.egret) {
      line(
        Path()
          ..moveTo(29, 44)
          ..lineTo(29, 58)
          ..moveTo(36, 43)
          ..lineTo(35, 59),
        0xff4e574f,
        2.5,
      );
      final body = Path()
        ..moveTo(6, 47)
        ..cubicTo(18, 37, 29, 30, 40, 32)
        ..cubicTo(35, 26, 26, 25, 31, 14)
        ..cubicTo(34, 6, 45, 6, 49, 12)
        ..lineTo(56, 15)
        ..lineTo(44, 17)
        ..cubicTo(38, 15, 34, 21, 41, 25)
        ..cubicTo(57, 38, 43, 53, 30, 51)
        ..close();
      fill(body, 0xffffffff);
      line(body, 0xff8da4b8, 1.3);
      fill(
        Path()
          ..moveTo(12, 46)
          ..quadraticBezierTo(25, 29, 40, 37)
          ..quadraticBezierTo(31, 48, 12, 46),
        0xffd4e3e9,
      );
      fill(
        Path()
          ..moveTo(47, 12)
          ..lineTo(64, 16)
          ..lineTo(46, 16)
          ..close(),
        0xff433c30,
      );
      dot(42, 12, 2, 0xff28281e);
    } else {
      final (back, wing, chest, stripe, beak) = switch (art) {
        BirdArt.whiteThroated => (
          0xff7a4133,
          0xff067584,
          0xfffff0d9,
          0xff34bfd4,
          0xffbc4638,
        ),
        BirdArt.myna => (
          0xff584033,
          0xff252420,
          0xff966d4b,
          0xffefc04c,
          0xffe1a035,
        ),
        BirdArt.bulbul => (
          0xff59564b,
          0xff292732,
          0xfff7f4ee,
          0xffdf4850,
          0xff253945,
        ),
        _ => (0xff0088a9, 0xff04546e, 0xffed8830, 0xff61d4dc, 0xff253945),
      };
      line(
        Path()
          ..moveTo(32, 44)
          ..lineTo(29, 53)
          ..moveTo(38, 44)
          ..lineTo(36, 52),
        0xffa55b29,
        2.6,
      );
      line(
        Path()
          ..moveTo(10, 54)
          ..lineTo(50, 51),
        0xff7c5935,
        4,
        round: true,
      );
      fill(
        Path()
          ..moveTo(23, 32)
          ..lineTo(4, 51)
          ..lineTo(22, 46)
          ..lineTo(33, 31)
          ..close(),
        wing,
      );
      final body = Path()
        ..moveTo(15, 43)
        ..cubicTo(17, 34, 23, 24, 28, 20)
        ..cubicTo(29, 7, 48, 4, 52, 18)
        ..lineTo(47, 26)
        ..cubicTo(47, 43, 37, 53, 15, 43)
        ..close();
      fill(body, chest);
      line(body, 0xffffffff, 1.4);
      fill(
        Path()
          ..moveTo(15, 42)
          ..quadraticBezierTo(15, 26, 29, 20)
          ..cubicTo(31, 5, 47, 6, 52, 18)
          ..lineTo(41, 23)
          ..lineTo(35, 21)
          ..close(),
        back,
      );
      fill(
        Path()
          ..moveTo(13, 43)
          ..quadraticBezierTo(21, 23, 37, 26)
          ..quadraticBezierTo(37, 40, 13, 43)
          ..close(),
        wing,
      );
      fill(
        Path()
          ..moveTo(19, 39)
          ..lineTo(33, 29)
          ..lineTo(27, 37)
          ..close(),
        stripe,
      );
      fill(
        Path()
          ..moveTo(48, 16)
          ..lineTo(64, 21)
          ..lineTo(47, 22)
          ..close(),
        beak,
      );
      fill(
        Path()
          ..moveTo(37, 20)
          ..lineTo(43, 23)
          ..lineTo(39, 27)
          ..lineTo(32, 23)
          ..close(),
        0xffffffff,
      );
      dot(44, 15.7, 2.9, 0xffffffff);
      dot(44.5, 16, 2, 0xff192539);
      if (art == BirdArt.bulbul) {
        fill(
          Path()
            ..moveTo(33, 16)
            ..lineTo(40, 2)
            ..lineTo(46, 13)
            ..close(),
          0xff262631,
        );
        dot(40, 21, 3.3, 0xffe03d34);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(BirdArtPainter oldDelegate) => oldDelegate.art != art;
}
