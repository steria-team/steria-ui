import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:steriaf/ui/widgets/steria_cat.dart';

/// The same mascot as drawing/research, preparing the update package.
/// Decoration only: its motion does not represent downloaded bytes.
class UpdateCat extends StatefulWidget {
  const UpdateCat({super.key});

  @override
  State<UpdateCat> createState() => _UpdateCatState();
}

class _UpdateCatState extends State<UpdateCat>
    with SingleTickerProviderStateMixin {
  final _time = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker((elapsed) {
    _time.value = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
  });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) || !TickerMode.of(context)) {
      _ticker.stop();
      _time.value = 0;
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      key: const ValueKey('update-cat-scene'),
      child: SizedBox(
        width: 64,
        height: 58,
        child: CustomPaint(painter: _UpdateCatPainter(_time)),
      ),
    ),
  );
}

class _UpdateCatPainter extends CustomPainter {
  _UpdateCatPainter(this.time) : super(repaint: time);

  final ValueNotifier<double> time;
  static const _ink = Color(0xFF4A4658);

  @override
  void paint(Canvas canvas, Size size) {
    final scene = Offset.zero & size;
    final panel = RRect.fromRectAndRadius(scene, const Radius.circular(13));
    canvas.save();
    canvas.clipRRect(panel);
    canvas.drawRect(
      scene,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF9CCBEA), Color(0xFFFDEBD3)],
        ).createShader(scene),
    );
    final scale = math.min(size.width / 64, size.height / 58);
    canvas
      ..translate((size.width - 64 * scale) / 2, (size.height - 58 * scale) / 2)
      ..scale(scale);
    canvas.drawOval(
      const Rect.fromLTWH(6, 47, 52, 9),
      Paint()..color = const Color(0xFFD0E0B4),
    );
    canvas
      ..translate(29, 51)
      ..scale(.68);
    const SteriaCat().paint(canvas, time.value, tool: _package);
    canvas.restore();
  }

  void _package(Canvas canvas, double time) {
    canvas.save();
    canvas.translate(0, 1.6 * math.sin(time * 3));
    final box = RRect.fromLTRBR(10, -27, 32, -8, const Radius.circular(4));
    canvas
      ..drawRRect(box, Paint()..color = const Color(0xFFFFF5D6))
      ..drawRRect(
        box,
        Paint()
          ..color = _ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    final arrow = Path()
      ..moveTo(21, -12)
      ..lineTo(21, -23)
      ..moveTo(17, -19)
      ..lineTo(21, -23)
      ..lineTo(25, -19);
    canvas.drawPath(
      arrow,
      Paint()
        ..color = const Color(0xFFE8743B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    for (final center in const [Offset(10, -14), Offset(31, -14)]) {
      canvas
        ..drawCircle(center, 3.8, Paint()..color = const Color(0xFFA9A6B4))
        ..drawCircle(
          center,
          3.8,
          Paint()
            ..color = _ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _UpdateCatPainter oldDelegate) =>
      oldDelegate.time != time;
}
