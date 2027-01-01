import 'dart:ui' as ui show Path;

import 'package:flutter/material.dart';

/// The mark of the building whose sheet is open.
class SelectedBuildingPin extends StatelessWidget {
  const SelectedBuildingPin({super.key});
  static const size = Size(40, 48);
  @override
  Widget build(BuildContext context) =>
      const IgnorePointer(child: CustomPaint(size: size, painter: _SelectedPinPainter()));
}

/// A blue pin with a white rim; its tip is the place of the building.
class _SelectedPinPainter extends CustomPainter {
  const _SelectedPinPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, 20);
    final shape = ui.Path()
      ..addOval(Rect.fromCircle(center: center, radius: 16));
    final pin = ui.Path.combine(PathOperation.union, shape, ui.Path()
      ..moveTo(center.dx - 14.4, center.dy + 7)
      ..lineTo(center.dx, size.height - 3)
      ..lineTo(center.dx + 14.4, center.dy + 7)
      ..close());
    canvas
      ..drawPath(pin.shift(const Offset(0, 1.5)), Paint()
        ..color = Colors.black26
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5))
      ..drawPath(pin, Paint()..color = const Color(0xFF0068D9))
      ..drawPath(pin, Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.5)
      ..drawCircle(center, 5.5, Paint()..color = Colors.white);
  }
  @override
  bool shouldRepaint(_SelectedPinPainter oldDelegate) => false;
}
