import 'package:flutter/cupertino.dart';

/// Keep familiar interactive iOS back gestures when motion is enabled, while
/// avoiding a sliding or flying transition for visitors with motion disabled.
class GlassRoute<T> extends CupertinoPageRoute<T> {
  GlassRoute({
    required super.builder,
    required this.reduceMotion,
    super.settings,
  });
  final bool reduceMotion;

  @override
  Duration get transitionDuration =>
      reduceMotion ? Duration.zero : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      reduceMotion ? Duration.zero : super.reverseTransitionDuration;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => reduceMotion
      ? child
      : super.buildTransitions(context, animation, secondaryAnimation, child);
}
