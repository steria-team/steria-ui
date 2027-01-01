import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'steria_motion.dart';

enum SteriaTabIconKind { search, map, settings }

/// The short, once-per-selection «Живой штрих» accents. The parent owns the
/// tab's label and selection semantics; this widget only paints its icon.
class SteriaTabIcon extends StatefulWidget {
  const SteriaTabIcon({
    super.key,
    required this.kind,
    required this.selected,
    required this.color,
    this.size = 25,
    this.replayToken = 0,
  });

  final SteriaTabIconKind kind;
  final bool selected;
  final Color color;
  final double size;

  /// Change when the already-selected tab is explicitly tapped again.
  final int replayToken;

  @override
  State<SteriaTabIcon> createState() => _SteriaTabIconState();
}

class _SteriaTabIconState extends State<SteriaTabIcon>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
    animationBehavior: AnimationBehavior.preserve,
  );
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = SteriaMotion.reduced(context);
    if (_reduced) _progress.reset();
  }

  @override
  void didUpdateWidget(covariant SteriaTabIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.kind != widget.kind || !widget.selected || _reduced) {
      _progress.reset();
    } else if (!oldWidget.selected ||
        oldWidget.replayToken != widget.replayToken) {
      _progress.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: CustomPaint(
          painter: _TabIconPainter(widget.kind, widget.color, _progress),
        ),
      ),
    ),
  );
}

class _TabIconPainter extends CustomPainter {
  _TabIconPainter(this.kind, this.color, this.progress)
    : super(repaint: progress);

  final SteriaTabIconKind kind;
  final Color color;
  final Animation<double> progress;
  static const _curve = Cubic(.2, .75, .25, 1);

  // All geometry uses the same 28-point grid as the approved mock-up. Keep
  // paths stable: an animation frame only changes the canvas transforms.
  static final _handle = Path()
    ..moveTo(17, 17)
    ..lineTo(24, 24);
  static final _mapLeft = Path()
    ..moveTo(3, 7)
    ..lineTo(10, 4)
    ..lineTo(10, 21)
    ..lineTo(3, 24)
    ..close();
  static final _mapCenter = Path()
    ..moveTo(10, 4)
    ..lineTo(18, 7)
    ..lineTo(18, 24)
    ..lineTo(10, 21);
  static final _mapRight = Path()
    ..moveTo(18, 7)
    ..lineTo(25, 4)
    ..lineTo(25, 21)
    ..lineTo(18, 24);
  static final _leftRoute = _dashes(const Offset(6, 13), const Offset(10, 11));
  static final _centerRoute = _dashes(
    const Offset(10, 11),
    const Offset(18, 16),
  );
  static final _rightRoute = _dashes(
    const Offset(18, 16),
    const Offset(22, 14),
  );
  static final _gear = _gearPath();

  static Path _dashes(Offset start, Offset end) {
    final delta = end - start;
    final length = delta.distance;
    final path = Path();
    for (var distance = 0.0; distance < length; distance += 4) {
      final from = start + delta * (distance / length);
      final to = start + delta * (math.min(distance + 1, length) / length);
      path
        ..moveTo(from.dx, from.dy)
        ..lineTo(to.dx, to.dy);
    }
    return path;
  }

  static Path _gearPath() {
    final path = Path();
    // Eight identical teeth make the final 45-degree pose exactly equivalent
    // to the rest pose, including when selection or Reduce Motion resets it.
    const angles = [-22.5, -13.0, -9.0, 9.0, 13.0, 22.5];
    const radii = [8.6, 8.6, 11.2, 11.2, 8.6, 8.6];
    for (var tooth = 0; tooth < 8; tooth++) {
      for (var point = 0; point < angles.length; point++) {
        final angle = (-90 + tooth * 45 + angles[point]) * math.pi / 180;
        final x = 14 + radii[point] * math.cos(angle);
        final y = 14 + radii[point] * math.sin(angle);
        if (tooth == 0 && point == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
    }
    return path..close();
  }

  double _value(double a, double b, double c, double d) {
    final t = _curve.transform(progress.value);
    if (t <= .35) return a + (b - a) * t / .35;
    if (t <= .7) return b + (c - b) * (t - .35) / .35;
    return c + (d - c) * (t - .7) / .3;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.save();
    canvas.scale(size.width / 28, size.height / 28);
    switch (kind) {
      case SteriaTabIconKind.search:
        pen.strokeWidth = 2.1;
        canvas.translate(_value(0, -2, 1, 0), _value(0, -1, 0, 0));
        canvas.translate(12, 12);
        canvas.rotate(_value(0, -10, 4, 0) * math.pi / 180);
        canvas.translate(-12, -12);
        canvas.drawCircle(const Offset(11.7, 11.7), 7.2, pen);
        canvas.drawPath(_handle, pen);
      case SteriaTabIconKind.map:
        pen.strokeWidth = 1.8;
        final fold = _value(1, .86, 1.04, 1);
        _leaf(canvas, pen, 10, fold, _mapLeft, _leftRoute);
        canvas.drawPath(_mapCenter, pen);
        canvas.drawPath(_centerRoute, pen);
        _leaf(canvas, pen, 18, fold, _mapRight, _rightRoute);
      case SteriaTabIconKind.settings:
        pen.strokeWidth = 1.9;
        canvas.translate(14, 14);
        // Use the identical raster pose at rest; 45 degrees is the next tooth.
        final turn = progress.value == 1 ? 0.0 : _value(0, 20, 49, 45);
        canvas.rotate(turn * math.pi / 180);
        canvas.translate(-14, -14);
        canvas.drawPath(_gear, pen);
        canvas.drawCircle(const Offset(14, 14), 4, pen);
    }
    canvas.restore();
  }

  void _leaf(
    Canvas canvas,
    Paint pen,
    double hinge,
    double fold,
    Path outline,
    Path route,
  ) {
    canvas.save();
    canvas.translate(hinge, 0);
    canvas.scale(fold, 1);
    canvas.translate(-hinge, 0);
    canvas.drawPath(outline, pen);
    canvas.drawPath(route, pen);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TabIconPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.color != color ||
      oldDelegate.progress != progress;
}
