import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'glass_route.dart';

/// The four shared elements supply the movement. Holding the two pages in
/// place instead of sliding a second independent page beneath them keeps the
/// photo's path vertical and the expanded rows in the correct place. Reuse
/// Cupertino's back-gesture detector, driven by the real route controller.
class GlassHouseMorphRoute<T> extends GlassRoute<T> {
  GlassHouseMorphRoute({required super.builder}) : super(reduceMotion: false);

  // The OS can enable Reduce Motion while the detail page is already open.
  bool _reduceNow = false;
  final _arrival = Completer<bool>();

  /// The actual controller's push, not the temporarily completed animation
  /// exposed while the Hero controller measures an offstage destination.
  Future<bool> get arrival => _arrival.future;

  @override
  TickerFuture didPush() {
    final push = super.didPush();
    push.then((_) {
      if (!_arrival.isCompleted) _arrival.complete(true);
    });
    return push;
  }

  @override
  void dispose() {
    if (!_arrival.isCompleted) _arrival.complete(false);
    super.dispose();
  }

  @override
  Duration get transitionDuration =>
      _reduceNow ? Duration.zero : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      _reduceNow ? Duration.zero : super.reverseTransitionDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      (context, animation, secondaryAnimation, allowSnapshotting, child) =>
          child;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    _reduceNow = MediaQuery.disableAnimationsOf(context);
    if (_reduceNow) return child;
    return super.buildTransitions(
      context,
      const AlwaysStoppedAnimation(1.0),
      secondaryAnimation,
      FadeTransition(
        opacity: animation.drive(
          CurveTween(curve: const Interval(0, .38, curve: Curves.easeOut)),
        ),
        child: child,
      ),
    );
  }
}
