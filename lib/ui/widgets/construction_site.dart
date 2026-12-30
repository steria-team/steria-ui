import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:steriaf/bloc/house/house.dart';

/// What to look at while an AI draws a building: a cat in a hard hat builds a
/// house. Each [stage] adds a floor, and the last one paints the house.
class ConstructionSite extends StatefulWidget {
  const ConstructionSite({
    super.key,
    required this.stage,
    this.topInset = 0,
    this.bottomInset = 0,
  });

  final IllustrationStage stage;

  /// Parts of the picture hidden by what lies over it.
  final double topInset;
  final double bottomInset;

  static const _texts = {
    IllustrationStage.queued: 'Готовлю стройплощадку',
    IllustrationStage.searching: 'Ищу фотографии здания',
    IllustrationStage.studying: 'Изучаю детали и выбираю ракурс',
    IllustrationStage.reviewing: 'Проверяю, видна ли уникальность',
    IllustrationStage.painting: 'Рисую здание',
  };

  @override
  State<ConstructionSite> createState() => _ConstructionSiteState();
}

class _ConstructionSiteState extends State<ConstructionSite>
    with SingleTickerProviderStateMixin {
  /// Seconds in which a stage gets about two thirds of its work done.
  static const _pace = 5.0;

  static const _textSpace = 74.0;

  final _site = ValueNotifier((time: 0.0, built: 0.0));
  late final Ticker _ticker = createTicker(_tick);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _ticker.stop();
      _stand();
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(ConstructionSite old) {
    super.didUpdateWidget(old);
    if (!_ticker.isActive) _stand();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _site.dispose();
    super.dispose();
  }

  void _stand() => _site.value = (time: 0, built: widget.stage.index + 0.7);

  void _tick(Duration elapsed) {
    final (:time, :built) = _site.value;
    final now = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    // The ticker starts from zero again after it was stopped.
    final passed = (now - time).clamp(0.0, 0.1);
    // Slows down before the end of a stage, because nobody knows how long the
    // stage takes.
    final left = widget.stage.index + 0.97 - built;
    _site.value = (
      time: now,
      built: built + left * (1 - math.exp(-passed / _pace)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stage = widget.stage;
    const color = Color(0xFF3B3A4A);
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _SitePainter(
              _site,
              stage: stage,
              top: widget.topInset,
              bottom: widget.bottomInset + _textSpace,
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: widget.bottomInset,
          height: _textSpace - 8,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(
                    ConstructionSite._texts[stage]!,
                    style: const TextStyle(
                      color: color,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'ИИ рисует здание, обычно это около минуты',
                  style: TextStyle(color: color, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final step in IllustrationStage.values)
                      Container(
                        width: 26,
                        height: 5,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          color: step.index <= stage.index
                              ? const Color(0xFFE8743B)
                              : Colors.white70,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Draws in a space of [_width] by [_height], where the ground is at y = 0 and
/// y grows down, like everywhere in Flutter.
class _SitePainter extends CustomPainter {
  _SitePainter(
    this.site, {
    required this.stage,
    required this.top,
    required this.bottom,
  }) : super(repaint: site);

  final ValueNotifier<({double time, double built})> site;
  final IllustrationStage stage;
  final double top;
  final double bottom;

  static const _width = 340.0;
  static const _height = 206.0;

  static const _ink = Color(0xFF4A4658);
  static const _plaster = Color(0xFFFBF6EA);
  static const _roof = Color(0xFF7FA79A);
  static const _orange = Color(0xFFF08A3C);
  static const _yellow = Color(0xFFF6C244);
  static const _fur = Color(0xFFA9A6B4);

  /// The floors from the bottom up, painted at the last stage.
  static const _walls = [
    Color(0xFFE9B7A0),
    Color(0xFFF4D58D),
    Color(0xFFF4D58D),
  ];
  static const _left = 96.0;
  static const _right = 236.0;
  static const _floor = 38.0;
  static const _base = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    final (:time, :built) = site.value;
    final ground = size.height - bottom;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF9CCBEA), Color(0xFFFDEBD3)],
        ).createShader(Rect.fromLTWH(0, 0, size.width, ground)),
    );
    canvas.drawRect(
      Rect.fromLTRB(0, ground, size.width, size.height),
      Paint()..color = const Color(0xFFCFE0B4),
    );
    final scale = math.min(size.width / _width, (ground - top) / _height);
    if (scale <= 0) return;
    // The sky and the ground go on past the sides of the scene.
    final half = size.width / 2 / scale;
    canvas
      ..save()
      ..translate(size.width / 2, ground)
      ..scale(scale);
    _sky(canvas, time, half);
    canvas.translate(-_width / 2, 0);
    _crane(canvas, time, built);
    _house(canvas, built);
    _cat(canvas, time);
    canvas.restore();
  }

  void _sky(Canvas canvas, double time, double half) {
    final sun = Offset(-half + 92, -158);
    canvas.drawCircle(
      sun,
      26,
      Paint()..color = _yellow.withValues(alpha: 0.35),
    );
    canvas.drawCircle(sun, 18, Paint()..color = _yellow);
    final white = Paint()..color = Colors.white.withValues(alpha: 0.85);
    for (final (start, y, speed, r) in const [
      (0.15, -150.0, 5.0, 11.0),
      (0.55, -186.0, 3.0, 8.0),
      (0.85, -122.0, 4.0, 9.0),
    ]) {
      final span = 2 * half + 80;
      final x = (start * span + time * speed) % span - half - 40;
      canvas
        ..drawCircle(Offset(x - r, y), r * 0.8, white)
        ..drawCircle(Offset(x, y - r * 0.4), r, white)
        ..drawCircle(Offset(x + r * 1.1, y), r * 0.75, white)
        ..drawRRect(
          RRect.fromLTRBR(
            x - r * 1.8,
            y,
            x + r * 1.85,
            y + r * 0.8,
            Radius.circular(r * 0.4),
          ),
          white,
        );
    }
    // Trees and a fence behind the house.
    final leaves = Paint()..color = const Color(0xFFA9C795);
    for (final x in [-half + 12, -half + 38, half - 30, half - 6]) {
      canvas.drawCircle(Offset(x, -14), 18, leaves);
    }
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

  /// How much of the part that starts at [from] stages is done.
  double _part(double built, double from, [double length = 0.8]) =>
      ((built - from) / length).clamp(0.0, 1.0);

  void _house(Canvas canvas, double built) {
    // The base, three floors, the roof with a turret, then the colours.
    final base = _part(built, 0);
    _draw(
      canvas,
      _box(_left - 5, -_base * base, _left - 5 + 150 * base, 0),
      const Color(0xFFB9B3BC),
    );
    for (var i = 0; i < 3; i++) {
      final part = _part(built, 1 + i * 0.8, 0.75);
      if (part > 0) _buildFloor(canvas, i, part);
    }
    final roof = _part(built, 3.4, 0.45);
    if (roof > 0) _buildRoof(canvas, roof, _plaster);

    final paint = _part(built, 4);
    if (paint <= 0) return;
    const top = -_base - 3 * _floor - 52;
    final edge = top * paint;
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, edge, _width, 0));
    for (var i = 0; i < 3; i++) {
      _buildFloor(canvas, i, 1, painted: true);
    }
    _buildRoof(canvas, 1, _roof);
    canvas.restore();
  }

  void _buildFloor(
    Canvas canvas,
    int floor,
    double part, {
    bool painted = false,
  }) {
    final bottom = -_base - floor * _floor;
    final height = _floor * part;
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, bottom - height - 1, _width, bottom + 1));
    _draw(
      canvas,
      _box(_left, bottom - height, _right, bottom),
      painted ? _walls[floor] : _plaster,
    );
    // Rows of bricks until the floor is plastered.
    if (part < 1) {
      for (var y = bottom - 6; y > bottom - height; y -= 6) {
        final odd = ((bottom - y) / 6).round().isOdd;
        _line(canvas, Offset(_left, y), Offset(_right, y), 0.5);
        for (var x = _left + (odd ? 7 : 14); x < _right; x += 14) {
          _line(canvas, Offset(x, y), Offset(x, y + 6), 0.5);
        }
      }
    }
    for (var i = 0; i < 5; i++) {
      final x = _left + 14 + i * 28;
      final door = floor == 0 && i == 2;
      final shape = Path()
        ..addRRect(
          RRect.fromLTRBAndCorners(
            x - 6,
            bottom - 29,
            x + 6,
            door ? bottom : bottom - 9,
            topLeft: Radius.circular(floor == 1 ? 6 : 2),
            topRight: Radius.circular(floor == 1 ? 6 : 2),
          ),
        );
      _draw(
        canvas,
        shape,
        !painted
            ? const Color(0xFFE4E1E6)
            : door
            ? const Color(0xFF9A6A4F)
            : const Color(0xFFBFE3F2),
        1.2,
      );
      if (!door) {
        _line(canvas, Offset(x, bottom - 28), Offset(x, bottom - 10), 0.8);
        _line(
          canvas,
          Offset(x - 6, bottom - 20),
          Offset(x + 6, bottom - 20),
          0.8,
        );
      }
    }
    if (part == 1) {
      _draw(
        canvas,
        _box(_left - 3, bottom - _floor, _right + 3, bottom - _floor + 4),
        Colors.white,
        1.2,
      );
    }
    canvas.restore();
  }

  void _buildRoof(Canvas canvas, double part, Color color) {
    const bottom = -_base - 3 * _floor;
    // Drops into place with a small bounce.
    final drop = -26 * (1 - Curves.bounceOut.transform(part));
    canvas
      ..save()
      ..translate(0, bottom + drop);
    _draw(
      canvas,
      Path()
        ..moveTo(_left - 6, 0)
        ..lineTo(_left + 10, -18)
        ..lineTo(_right - 10, -18)
        ..lineTo(_right + 6, 0)
        ..close(),
      color,
    );
    const middle = (_left + _right) / 2;
    _draw(
      canvas,
      _box(middle - 13, -30, middle + 13, -10),
      color == _plaster ? _plaster : _walls[1],
    );
    _draw(
      canvas,
      Path()..addOval(
        Rect.fromCircle(center: const Offset(middle, -20), radius: 5),
      ),
      const Color(0xFFBFE3F2),
      1.2,
    );
    _draw(
      canvas,
      Path()
        ..moveTo(middle - 15, -30)
        ..quadraticBezierTo(middle - 12, -44, middle, -46)
        ..quadraticBezierTo(middle + 12, -44, middle + 15, -30)
        ..close(),
      color,
    );
    _line(canvas, const Offset(middle, -46), const Offset(middle, -52), 2);
    canvas.restore();
  }

  void _crane(Canvas canvas, double time, double built) {
    const mast = 290.0;
    const top = -186.0;
    const jib = 168.0;
    for (var y = 0.0; y > top + 12; y -= 14) {
      _line(
        canvas,
        Offset(mast - 5, y),
        Offset(mast + 5, y - 14),
        1.2,
        _orange,
      );
      _line(
        canvas,
        Offset(mast + 5, y),
        Offset(mast - 5, y - 14),
        1.2,
        _orange,
      );
    }
    _line(
      canvas,
      const Offset(mast - 5, 0),
      const Offset(mast - 5, top + 8),
      2.4,
      _orange,
    );
    _line(
      canvas,
      const Offset(mast + 5, 0),
      const Offset(mast + 5, top + 8),
      2.4,
      _orange,
    );
    _line(
      canvas,
      const Offset(mast - jib, top + 8),
      const Offset(mast + 34, top + 8),
      4,
      _orange,
    );
    _line(
      canvas,
      const Offset(mast, top - 8),
      const Offset(mast - 110, top + 7),
      1,
    );
    _line(
      canvas,
      const Offset(mast, top - 8),
      const Offset(mast + 32, top + 7),
      1,
    );
    _line(
      canvas,
      const Offset(mast, top - 8),
      const Offset(mast, top + 8),
      2.4,
      _orange,
    );
    _draw(
      canvas,
      _box(mast + 20, top + 8, mast + 34, top + 24, 2),
      const Color(0xFFB9B3BC),
    );
    _draw(canvas, _box(mast - 10, top + 8, mast + 8, top + 26, 3), _yellow);
    _draw(
      canvas,
      _box(mast - 7, top + 11, mast, top + 19),
      const Color(0xFFBFE3F2),
      1,
    );

    // The trolley goes along the jib, and the load swings under it.
    final trolley = mast - 88 + 34 * math.sin(time * 0.5);
    // Never lower than what is built.
    final floors = _part(built, 1, 2.4) * 3;
    final low = -_base - floors * _floor - 34;
    final rope = math.max(
      12.0,
      (low - top - 8) * (0.62 + 0.3 * math.sin(time * 0.8)),
    );
    canvas
      ..save()
      ..translate(trolley, top + 10)
      ..rotate(0.07 * math.sin(time * 1.7));
    _line(canvas, Offset.zero, Offset(0, rope), 1);
    if (built < 3.4) {
      _line(canvas, Offset(0, rope), Offset(-9, rope + 7), 1);
      _line(canvas, Offset(0, rope), Offset(9, rope + 7), 1);
      _draw(
        canvas,
        _box(-12, rope + 7, 12, rope + 17),
        const Color(0xFFE2A184),
      );
      _line(canvas, Offset(-12, rope + 12), Offset(12, rope + 12), 0.7);
      _line(canvas, Offset(-4, rope + 7), Offset(-4, rope + 12), 0.7);
      _line(canvas, Offset(4, rope + 12), Offset(4, rope + 17), 0.7);
    } else {
      canvas.drawCircle(Offset(0, rope + 2), 2.5, Paint()..color = _ink);
    }
    canvas.restore();
  }

  void _cat(Canvas canvas, double time) {
    canvas
      ..save()
      ..translate(48, 0);
    // A pile of bricks to stand on.
    for (final (x, y) in const [(-24.0, 0.0), (-6.0, 0.0), (12.0, 0.0)]) {
      _draw(canvas, _box(x, y - 8, x + 17, y), const Color(0xFFE2A184), 1.2);
    }
    canvas.translate(2, -8 - 1.2 * math.sin(time * 5).abs());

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

    _tool(canvas, time);

    // The head, which looks at the work from time to time.
    canvas
      ..translate(0, -42)
      ..rotate(0.06 * math.sin(time * 1.3));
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
      if (blink) {
        _line(canvas, Offset(side * 8 - 3, 0), Offset(side * 8 + 3, 0));
      } else {
        canvas
          ..drawCircle(Offset(side * 8, 0), 3.2, Paint()..color = _ink)
          ..drawCircle(
            Offset(side * 8 + 1, -1.2),
            1.1,
            Paint()..color = Colors.white,
          );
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
      Path()
        ..moveTo(-4, 7.5)
        ..quadraticBezierTo(-2, 10, 0, 7)
        ..quadraticBezierTo(2, 10, 4, 7.5),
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
    canvas.restore();
  }

  /// A paw with what the work of the [stage] needs.
  void _tool(Canvas canvas, double time) {
    canvas
      ..save()
      ..translate(11, -23);
    final knock = stage == IllustrationStage.queued;
    canvas.rotate(
      knock
          ? -0.5 + 0.5 * math.sin(time * 7).abs()
          : -0.35 + 0.22 * math.sin(time * 3),
    );
    switch (stage) {
      case IllustrationStage.queued:
        _line(
          canvas,
          const Offset(15, 4),
          const Offset(15, -16),
          3,
          const Color(0xFF9A6A4F),
        );
        _draw(canvas, _box(8, -22, 23, -14, 2), const Color(0xFF8E93A6), 1.2);
      case IllustrationStage.searching || IllustrationStage.studying:
        _line(
          canvas,
          const Offset(15, 2),
          const Offset(19, -9),
          3.4,
          const Color(0xFF9A6A4F),
        );
        _draw(
          canvas,
          Path()..addOval(
            Rect.fromCircle(center: const Offset(23, -19), radius: 10),
          ),
          const Color(0xCCDFF4FC),
          2.4,
        );
        _line(
          canvas,
          const Offset(18, -20),
          const Offset(22, -25),
          1.6,
          Colors.white,
        );
      case IllustrationStage.reviewing:
        _draw(canvas, _box(8, -26, 31, 4, 2), const Color(0xFF9A6A4F), 1.2);
        _draw(canvas, _box(10.5, -22, 28.5, 1, 1), Colors.white, 0.8);
        for (final (i, y) in const [-17.0, -11.0, -5.0].indexed) {
          _line(canvas, Offset(19, y), Offset(26, y), 1);
          if (time % 4 > i + 0.5) {
            const green = Color(0xFF4FA36B);
            _line(canvas, Offset(12.5, y), Offset(14, y + 2), 1.6, green);
            _line(canvas, Offset(14, y + 2), Offset(17, y - 2), 1.6, green);
          }
        }
      case IllustrationStage.painting:
        _line(
          canvas,
          const Offset(15, 5),
          const Offset(21, -14),
          3,
          const Color(0xFF9A6A4F),
        );
        _draw(
          canvas,
          Path()
            ..moveTo(17, -13)
            ..lineTo(25, -11)
            ..quadraticBezierTo(29, -20, 24, -28)
            ..quadraticBezierTo(17, -21, 17, -13)
            ..close(),
          const Color(0xFFE8743B),
          1.2,
        );
    }
    // The arm.
    _line(canvas, Offset.zero, const Offset(14, 0), 8);
    _line(canvas, Offset.zero, const Offset(14, 0), 5.4, _fur);
    canvas.drawCircle(const Offset(15, 0), 3.2, Paint()..color = Colors.white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SitePainter old) =>
      old.stage != stage || old.top != top || old.bottom != bottom;
}
