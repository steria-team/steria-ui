import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

/// A little investigator, matching the construction-site cat's palette.
/// Only the actual backend stage controls the discrete progress indicators.
class ResearchDesk extends StatefulWidget {
  const ResearchDesk({
    super.key,
    required this.stage,
    this.label,
    this.active = true,
  });
  final String stage;
  final String? label;
  final bool active;
  static const stages = <String, String>{
    'identification': 'Определяем здание',
    'research': 'Ищем сведения о здании',
    'checking_sources': 'Сверяем источники',
    'photos': 'Ищем фото с разрешением на использование',
    'saving': 'Сохраняем найденные сведения',
  };
  @override
  State<ResearchDesk> createState() => _ResearchDeskState();
}

class _ResearchDeskState extends State<ResearchDesk>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(ResearchDesk old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _syncMotion();
  }

  void _syncMotion() {
    if (!widget.active || MediaQuery.disableAnimationsOf(context)) {
      _motion.stop();
      _motion.value = 0;
    } else if (!_motion.isAnimating) {
      _motion.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    final accent = colors?.accent ?? Theme.of(context).colorScheme.primary;
    final inactive =
        colors?.separator ??
        Theme.of(context).colorScheme.surfaceContainerHighest;
    final labels = ResearchDesk.stages;
    final index = labels.keys.toList().indexOf(widget.stage);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 116,
          width: 180,
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _motion,
              builder: (_, _) =>
                  CustomPaint(painter: _DeskPainter(_motion.value)),
            ),
          ),
        ),
        Semantics(
          liveRegion: true,
          child: Text(
            widget.label ?? labels[widget.stage] ?? 'Ищем сведения…',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 10),
        if (index >= 0)
          Semantics(
            label: 'Текущий этап: ${labels[widget.stage]}',
            child: Row(
              children: [
                for (var i = 0; i < labels.length; i++)
                  Expanded(
                    child: Container(
                      height: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: i <= index ? accent : inactive,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
              ],
            ),
          )
        else if (widget.active && !MediaQuery.disableAnimationsOf(context))
          const LinearProgressIndicator(minHeight: 4)
        else
          Container(height: 4, color: inactive),
        const SizedBox(height: 8),
        Text(
          widget.active
              ? 'Это может занять несколько минут.'
              : 'Последний известный этап.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}

class _DeskPainter extends CustomPainter {
  const _DeskPainter(this.motion);
  final double motion;
  static const ink = Color(0xFF4A4658),
      fur = Color(0xFFA9A6B4),
      orange = Color(0xFFF08A3C),
      yellow = Color(0xFFF6C244),
      paper = Color(0xFFFBF6EA),
      pink = Color(0xFFDFB0AF);
  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width / 180, size.height / 116);
    canvas.save();
    canvas.translate((size.width - 180 * s) / 2, (size.height - 116 * s) / 2);
    canvas.scale(s);
    void fill(Path path, Color color) {
      canvas.drawPath(path, Paint()..color = color);
      canvas.drawPath(
        path,
        Paint()
          ..color = ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round,
      );
    }

    void oval(Rect r, Color color) => fill(Path()..addOval(r), color);
    void box(
      double l,
      double t,
      double r,
      double b,
      Color color, [
      double radius = 3,
    ]) => fill(
      Path()..addRRect(RRect.fromLTRBR(l, t, r, b, Radius.circular(radius))),
      color,
    );
    void line(Offset a, Offset b, [Color c = ink, double width = 1.4]) =>
        canvas.drawLine(
          a,
          b,
          Paint()
            ..color = c
            ..strokeWidth = width
            ..strokeCap = StrokeCap.round,
        );
    // Background lamp and shelves remain static; only a newspaper corner tilts.
    box(7, 18, 173, 109, const Color(0xFFD6CFDA), 12);
    box(13, 23, 167, 88, const Color(0xFFECE7E5), 8);
    box(20, 30, 50, 36, orange);
    box(55, 30, 68, 36, yellow);
    box(142, 40, 148, 84, ink);
    oval(const Rect.fromLTWH(132, 78, 27, 6), ink);
    fill(
      Path()
        ..moveTo(132, 39)
        ..lineTo(157, 39)
        ..lineTo(163, 53)
        ..lineTo(126, 53)
        ..close(),
      yellow,
    );
    // Shapely ears and little grey-lilac face.
    fill(
      Path()
        ..moveTo(65, 45)
        ..lineTo(58, 21)
        ..quadraticBezierTo(70, 20, 79, 37)
        ..lineTo(101, 36)
        ..quadraticBezierTo(110, 18, 123, 22)
        ..lineTo(118, 47)
        ..close(),
      fur,
    );
    fill(
      Path()
        ..moveTo(65, 29)
        ..lineTo(74, 39)
        ..lineTo(65, 39)
        ..close(),
      pink,
    );
    fill(
      Path()
        ..moveTo(113, 29)
        ..lineTo(106, 39)
        ..lineTo(116, 39)
        ..close(),
      pink,
    );
    oval(const Rect.fromLTWH(66, 55, 54, 37), orange);
    oval(const Rect.fromLTWH(58, 34, 66, 47), fur);
    oval(const Rect.fromLTWH(76, 57, 6, 8), ink);
    oval(const Rect.fromLTWH(102, 57, 6, 8), ink);
    fill(
      Path()
        ..moveTo(88, 64)
        ..lineTo(98, 64)
        ..lineTo(93, 69)
        ..close(),
      pink,
    );
    line(const Offset(93, 69), const Offset(93, 72));
    line(const Offset(62, 63), const Offset(54, 61));
    line(const Offset(62, 68), const Offset(53, 70));
    line(const Offset(121, 63), const Offset(130, 61));
    line(const Offset(121, 68), const Offset(130, 70));
    // Newspapers and desk.
    box(13, 84, 167, 99, const Color(0xFFC18E6C), 4);
    canvas.save();
    canvas.translate(92, 90);
    canvas.rotate(.05 * math.sin(motion * math.pi));
    fill(
      Path()
        ..moveTo(-46, -26)
        ..lineTo(-4, -19)
        ..lineTo(0, 1)
        ..lineTo(-43, -7)
        ..close(),
      paper,
    );
    fill(
      Path()
        ..moveTo(-4, -19)
        ..lineTo(40, -28)
        ..lineTo(43, -8)
        ..lineTo(0, 1)
        ..close(),
      paper,
    );
    for (var j = 0; j < 3; j++) {
      line(Offset(-40, -20 + j * 4), Offset(-13, -15 + j * 4), ink, .8);
      line(Offset(8, -17 + j * 4), Offset(35, -22 + j * 4), ink, .8);
    }
    canvas.restore();
    oval(const Rect.fromLTWH(53, 75, 16, 10), fur);
    oval(const Rect.fromLTWH(115, 75, 16, 10), fur);
    box(22, 99, 158, 108, const Color(0xFFAE785C), 2);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DeskPainter old) => old.motion != motion;
}
