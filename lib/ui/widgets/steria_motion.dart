import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Shared response/settling contract. MotionScope already combines OS Reduce
/// Motion and the app preference (OS always wins). User gestures are direct.
abstract final class SteriaMotion {
  static const curve = Curves.easeOutCubic;
  static const pressIn = Duration(milliseconds: 65);
  static const pressMinimum = Duration(milliseconds: 90);
  static const pressOut = Duration(milliseconds: 180);
  static const transition = Duration(milliseconds: 280);
  static const tapSettle = Duration(milliseconds: 220);
  static const scrollToTop = Duration(milliseconds: 300);
  static const loadingDelay = Duration(milliseconds: 200);
  static const reducedFade = Duration(milliseconds: 120);
  static const minimumTarget = 44.0;
  static final flingSpring = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 350), bounce: .12,
  );
  static bool reduced(BuildContext context) => MediaQuery.disableAnimationsOf(context);
  static Duration movement(BuildContext context, [Duration duration = transition]) =>
      reduced(context) ? Duration.zero : duration;
  static Duration fade(BuildContext context, [Duration duration = pressOut]) =>
      reduced(context) ? reducedFade : duration;

  /// Resist movement beyond the edge continuously rather than hitting a wall.
  /// Units are tabs, not pixels; valid movement remains exactly one-to-one.
  static double rubberBand(double position, double max) {
    final edge = position.clamp(0.0, max).toDouble();
    final overflow = position - edge;
    return edge + overflow * .28 / (1 + overflow.abs() * .8);
  }

  /// Project the drag release along its velocity before choosing a destination.
  /// Limit extreme velocities to ensure short, interruptible settling.
  static int tabDestination(double position, double velocity, int count) =>
      (position + velocity.clamp(-8.0, 8.0) * .17)
          .round().clamp(0, math.max(0, count - 1)).toInt();
}
