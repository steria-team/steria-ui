import 'package:flutter/material.dart';

/// The concise, lower caption used by the construction-site loader and by
/// research. Stage segments represent server stages, never elapsed time.
class SteriaProgressCaption extends StatelessWidget {
  const SteriaProgressCaption({
    super.key,
    required this.title,
    required this.help,
    required this.count,
    required this.current,
    this.highlightPast = true,
    this.active = true,
  });
  final String title, help;
  final int count, current;
  final bool highlightPast, active;
  static const textColor = Color(0xFF3B3A4A);
  static const progressColor = Color(0xFFE8743B);
  static const height = 74.0;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      key: const ValueKey('steria-progress-caption'),
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: textColor,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            help,
            textAlign: TextAlign.center,
            style: const TextStyle(color: textColor, fontSize: 13),
          ),
          const SizedBox(height: 8),
          if (current >= 0)
            Semantics(
              label: 'Текущий этап: $title',
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var step = 0; step < count; step++)
                    Container(
                      key: ValueKey('steria-progress-segment-$step'),
                      width: 26,
                      height: 5,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color:
                            (highlightPast ? step <= current : step == current)
                            ? progressColor
                            : Colors.white70,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                ],
              ),
            )
          else
            SizedBox(
              width: count * 32.0,
              height: 5,
              child: active && !MediaQuery.disableAnimationsOf(context)
                  ? const LinearProgressIndicator(
                      key: ValueKey('steria-progress-indeterminate'),
                      color: progressColor,
                      backgroundColor: Colors.white70,
                      borderRadius: BorderRadius.all(Radius.circular(3)),
                    )
                  : const DecoratedBox(
                      key: ValueKey('steria-progress-static-track'),
                      decoration: BoxDecoration(
                        color: Colors.white70,
                        borderRadius: BorderRadius.all(Radius.circular(3)),
                      ),
                    ),
            ),
        ],
      ),
    );
  }
}
