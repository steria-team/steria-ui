import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'steria_cat.dart';

import 'steria_progress_caption.dart';

/// A little investigator, matching the construction-site cat's palette.
/// Only the actual backend stage controls the discrete progress indicators.
class ResearchDesk extends StatefulWidget {
  const ResearchDesk({
    super.key,
    required this.stage,
    this.label,
    this.active = true,
    this.checkingStatus = false,
    this.algorithm,
    this.awaitingStart = false,
  });
  final String stage;
  final String? label;
  final bool active;
  final bool checkingStatus;
  final String? algorithm;
  final bool awaitingStart;
  static const stages = <String, String>{
    'identification': 'Определяю здание',
    'research': 'Ищу сведения',
    'checking_sources': 'Сверяю источники',
    'photos': 'Ищу лицензированное фото',
    'saving': 'Сохраняю сведения',
  };
  static const managedStages = <String, String>{
    'identification': 'Определяю здание',
    'searching_web': 'Ищу веб-источники',
    'reading_sources': 'Читаю источники',
    'extracting': 'Извлекаю сведения',
    'checking_sources': 'Сверяю источники',
    'photos': 'Ищу лицензированное фото',
    'saving': 'Сохраняю сведения',
  };
  static String? stageLabel(String? stage) =>
      managedStages[stage] ?? stages[stage];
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
    final managed =
        widget.algorithm == 'managed' ||
        [
          'searching_web',
          'reading_sources',
          'extracting',
        ].contains(widget.stage);
    final labels = managed ? ResearchDesk.managedStages : ResearchDesk.stages;
    final index = labels.keys.toList().indexOf(widget.stage);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          width: double.infinity,
          height: 224,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFF9CCBEA), Color(0xFFFDEBD3)],
                  ),
                ),
              ),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: SteriaProgressCaption.height + 14,
                child: ColoredBox(color: Color(0xFFCFE0B4)),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                bottom: SteriaProgressCaption.height,
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _motion,
                    builder: (_, _) =>
                        CustomPaint(painter: _DeskPainter(_motion.value)),
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 0,
                height: SteriaProgressCaption.height - 8,
                child: SteriaProgressCaption(
                  title:
                      widget.label ??
                      ResearchDesk.stageLabel(widget.stage) ??
                      'Ищу сведения…',
                  help: widget.checkingStatus
                      ? 'Проверяю состояние…'
                      : widget.awaitingStart
                      ? (widget.active
                            ? 'Жду подтверждения'
                            : 'Проверьте состояние')
                      : !widget.active
                      ? 'Последний известный этап'
                      : 'Карточку можно закрыть',
                  current: index,
                  count: labels.length,
                  highlightPast: !managed,
                  active: widget.active,
                ),
              ),
            ],
          ),
        ),
      ),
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
      paper = Color(0xFFFBF6EA);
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
    // The exact same cat as the construction site, with a loupe instead
    // of construction tools. Its feet are concealed by the desk.
    canvas.save();
    canvas.translate(91, 91);
    canvas.scale(1.05);
    const SteriaCat().paint(
      canvas,
      motion * 3,
      tool: (canvas, time) {
        final offset = 2 * math.sin(time * 3);
        line(Offset(12, -24), Offset(27, -39 + offset), ink, 3);
        oval(
          Rect.fromCenter(
            center: Offset(29, -44 + offset),
            width: 18,
            height: 18,
          ),
          const Color(0xFFB6DBE7),
        );
        line(
          Offset(25, -48 + offset),
          Offset(29, -50 + offset),
          Colors.white,
          1.8,
        );
        oval(const Rect.fromLTWH(8, -28, 10, 9), fur);
      },
    );
    canvas.restore();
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
    box(22, 99, 158, 108, const Color(0xFFAE785C), 2);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DeskPainter old) => old.motion != motion;
}
