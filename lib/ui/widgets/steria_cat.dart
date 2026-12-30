import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Static expressions for evidence badges use the same character, not emoji.
enum SteriaCatMood {
  working,
  confident,
  attentive,
  thinking,
  conflict,
  unknown,
}

/// Same character in the construction and research scenes. Feet are at (0,0).
/// Only the workplace and the tool differ; expressions, vest and helmet match.
class SteriaCat {
  const SteriaCat();
  static const _ink = Color(0xFF4A4658);
  static const _orange = Color(0xFFF08A3C);
  static const _yellow = Color(0xFFF6C244);
  static const _fur = Color(0xFFA9A6B4);

  void paint(
    Canvas canvas,
    double time, {
    required void Function(Canvas, double) tool,
  }) {
    canvas.save();
    // The tail.
    final wag = 5 * math.sin(time * 2.6);
    final tail = Path()
      ..moveTo(-12, -6)
      ..quadraticBezierTo(-30, -6, -27 + wag, -28);
    for (final (width, color) in const [(8.0, _ink), (5.0, _fur)]) {
      canvas.drawPath(
        tail,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );
    }
    // The body in a vest.
    _draw(canvas, _box(-14, -32, 14, 0, 12), _fur);
    _draw(canvas, _box(-13, -28, 13, -9, 6), _orange, 1.2);
    _line(
      canvas,
      const Offset(-12, -18),
      const Offset(12, -18),
      3,
      const Color(0xFFFFF3B0),
    );
    _draw(canvas, _box(-12, -5, -2, 1, 3), Colors.white, 1.2);
    _draw(canvas, _box(2, -5, 12, 1, 3), Colors.white, 1.2);

    tool(canvas, time);

    // The head, which looks at the work from time to time.
    canvas
      ..translate(0, -42)
      ..rotate(0.06 * math.sin(time * 1.3));
    _head(canvas, time, SteriaCatMood.working);
    canvas.restore();
  }

  /// The original head proportions, fur and yellow hard hat, with a static
  /// expression appropriate to the fact's actual evidence state.
  void paintBadge(Canvas canvas, Size size, SteriaCatMood mood) {
    canvas.save();
    canvas.translate(size.width / 2, size.height * .61);
    canvas.scale(math.min(size.width / 48, size.height / 42));
    _head(canvas, 0, mood);
    canvas.restore();
  }

  void _head(Canvas canvas, double time, SteriaCatMood mood) {
    for (final side in const [-1.0, 1.0]) {
      _draw(
        canvas,
        Path()
          ..moveTo(side * 16, -4)
          ..lineTo(side * 18, -20)
          ..lineTo(side * 5, -13)
          ..close(),
        _fur,
      );
    }
    _draw(
      canvas,
      Path()
        ..addOval(Rect.fromCenter(center: Offset.zero, width: 37, height: 29)),
      _fur,
    );
    final blink = time % 3.4 > 3.2;
    for (final side in const [-1.0, 1.0]) {
      final eye = side * 8;
      if (blink || mood == SteriaCatMood.unknown) {
        _line(canvas, Offset(eye - 3, 0), Offset(eye + 3, 0));
      } else if (mood == SteriaCatMood.confident) {
        canvas.drawPath(
          Path()
            ..moveTo(eye - 3.5, 1)
            ..quadraticBezierTo(eye, -3, eye + 3.5, 1),
          Paint()
            ..color = _ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.7
            ..strokeCap = StrokeCap.round,
        );
      } else {
        final gaze = mood == SteriaCatMood.thinking
            ? const Offset(1, -1)
            : Offset.zero;
        canvas
          ..drawCircle(
            Offset(eye, 0) + gaze,
            mood == SteriaCatMood.attentive ? 3.8 : 3.2,
            Paint()..color = _ink,
          )
          ..drawCircle(
            Offset(eye + 1, -1.2) + gaze,
            1.1,
            Paint()..color = Colors.white,
          );
        if (mood == SteriaCatMood.conflict) {
          _line(
            canvas,
            Offset(eye - side * 3, -5),
            Offset(eye + side * 3, -7),
            1.7,
          );
        } else if (mood == SteriaCatMood.thinking && side == 1) {
          _line(canvas, Offset(eye - 3, -6), Offset(eye + 3, -8), 1.5);
        }
      }
      canvas.drawCircle(
        Offset(side * 13, 5.5),
        2.8,
        Paint()..color = const Color(0x66F08A8A),
      );
      _line(canvas, Offset(side * 14, 3), Offset(side * 23, 1.5), 0.8);
      _line(canvas, Offset(side * 14, 5), Offset(side * 23, 6), 0.8);
    }
    _draw(
      canvas,
      Path()
        ..moveTo(-2, 4)
        ..lineTo(2, 4)
        ..lineTo(0, 6)
        ..close(),
      const Color(0xFFE88B8B),
      0.8,
    );
    canvas.drawPath(
      switch (mood) {
        SteriaCatMood.conflict =>
          Path()
            ..moveTo(-4, 10)
            ..quadraticBezierTo(0, 5, 4, 10),
        SteriaCatMood.thinking || SteriaCatMood.unknown =>
          Path()
            ..moveTo(-3, 8)
            ..lineTo(3, 8),
        _ =>
          Path()
            ..moveTo(-4, 7.5)
            ..quadraticBezierTo(-2, 10, 0, 7)
            ..quadraticBezierTo(2, 10, 4, 7.5),
      },
      Paint()
        ..color = _ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round,
    );
    // The hard hat, between the ears.
    _draw(
      canvas,
      Path()
        ..moveTo(-12, -9)
        ..quadraticBezierTo(-12, -24, 0, -24)
        ..quadraticBezierTo(12, -24, 12, -9)
        ..close(),
      _yellow,
    );
    _draw(canvas, _box(-15, -11, 15, -7.5, 2), _yellow);
    _line(
      canvas,
      const Offset(0, -23),
      const Offset(0, -12),
      2.4,
      const Color(0xFFFFE9A8),
    );
  }

  /// Fills [shape] and draws its outline.
  void _draw(Canvas canvas, Path shape, Color color, [double width = 1.6]) {
    canvas
      ..drawPath(shape, Paint()..color = color)
      ..drawPath(
        shape,
        Paint()
          ..color = _ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
  }

  void _line(
    Canvas canvas,
    Offset from,
    Offset to, [
    double width = 1.6,
    Color color = _ink,
  ]) => canvas.drawLine(
    from,
    to,
    Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round,
  );

  Path _box(
    double left,
    double top,
    double right,
    double bottom, [
    double radius = 1,
  ]) => Path()
    ..addRRect(
      RRect.fromLTRBR(left, top, right, bottom, Radius.circular(radius)),
    );
}
