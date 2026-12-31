import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'steria_motion.dart';
import 'steria_sheet.dart';

/// Reuses the sheet's actual pointer/scroll gesture surfaces for the two
/// root-gated overlays (onboarding and release), which cannot be navigator
/// routes because they deliberately keep the update banner and routing gate.
class SteriaOverlayDrag {
  const SteriaOverlayDrag._(this._state);
  final _SteriaOverlaySheetMotionState _state;

  bool get dragging => _state._dragging;
  bool get settlingDismiss => _state._settlingDismiss;

  Widget handle({Key? key, required Widget child}) => SteriaSheetHandleDrag(
    key: key, onCatch: _state._catch, onResume: _state._resume,
    onStart: _state._start, onDelta: _state._delta,
    onEnd: _state._end, onCancel: _state._cancel, child: child,
  );

  Widget body({
    required Widget child,
    bool Function()? atTop,
    bool Function(Offset globalPosition)? canStart,
    ScrollController? retainScrollRecognizer,
  }) => SteriaSheetBodyDrag(
    atTop: atTop, canStart: canStart, enabled: _state._canDrag,
    lockScrollPhysics: retainScrollRecognizer == null,
    onCatch: _state._catch, onResume: _state._resume,
    onStart: _state._start,
    onDelta: (pixels) {
      // Onboarding has a horizontal recognizer and live demo in the same
      // subtree. Keep its outer Scrollable attached throughout the pointer
      // sequence, but once the sheet owns a top drag do not scroll its list
      // away from that boundary on a reversal.
      if (_state._dragging && retainScrollRecognizer != null &&
          retainScrollRecognizer.hasClients &&
          retainScrollRecognizer.offset > .5) {
        retainScrollRecognizer.jumpTo(0);
      }
      _state._delta(pixels);
    },
    onEnd: _state._end, onCancel: _state._cancel,
    child: child,
  );
}

/// Single-height sheet motion for an overlay whose close must persist through
/// a cubit rather than pop a navigator route. Uses the same projected
/// physical destination, rubber edge, bounded settle, and shared gestures as
/// a modal sheet. Direct finger movement is never disabled by Reduce Motion.
/// The independent horizontal offset is only for onboarding's existing
/// horizontal page navigation, not a second vertical drag animation.
class SteriaOverlaySheetMotion extends StatefulWidget {
  const SteriaOverlaySheetMotion({
    super.key,
    required this.onDismissed,
    required this.builder,
    this.offsetKey,
    this.dragEnabled = true,
    this.horizontalOffset = 0,
    this.horizontalDragging = false,
  });
  final VoidCallback onDismissed;
  final Widget Function(BuildContext, SteriaOverlayDrag) builder;
  final Key? offsetKey;
  final bool dragEnabled, horizontalDragging;
  final double horizontalOffset;

  @override
  State<SteriaOverlaySheetMotion> createState() => _SteriaOverlaySheetMotionState();
}

class _SteriaOverlaySheetMotionState extends State<SteriaOverlaySheetMotion>
    with SingleTickerProviderStateMixin {
  final _surface = GlobalKey();
  late final AnimationController _motion = AnimationController.unbounded(vsync: this, value: 1);
  late final _driver = SteriaOverlayDrag._(this);
  Timer? _limit;
  int _revision = 0;
  double _extent = 1, _raw = 1;
  bool _dragging = false, _settlingDismiss = false, _closed = false;

  bool _canDrag() => !_closed && (widget.dragEnabled || _dragging);

  void _stop() {
    _limit?.cancel();
    _revision++;
    _motion.stop();
  }

  bool _catch() {
    // A close may have reached its last visual frame but not yet committed.
    // Catch the outstanding dismissal as well as an actively ticking spring.
    if (!_canDrag() || (!_motion.isAnimating && !_settlingDismiss)) return false;
    _stop();
    if (_settlingDismiss) setState(() => _settlingDismiss = false);
    return true;
  }

  void _resume() {
    if (!_dragging && _canDrag()) _settle(open: true);
  }

  void _start() {
    if (!_canDrag()) return;
    _stop();
    final actual = _surface.currentContext?.size?.height;
    if (actual != null && actual > 0) {
      // Include the safe bottom gap so the dismissed surface leaves the
      // screen, while using this same extent in both directions (1:1 px).
      final newExtent = actual + MediaQuery.paddingOf(context).bottom + 24;
      final currentPixels = (1 - _motion.value) * _extent;
      _extent = newExtent;
      _motion.value = 1 - currentPixels / _extent;
    }
    _raw = _motion.value;
    _dragging = true;
    // The active gesture itself has no visual state beyond the motion
    // transform. Rebuilding an interactive descendant during pointer-down
    // can retire its hit-test route; keep it attached until a real change
    // of the closing/interactivity state.
    if (_settlingDismiss) setState(() => _settlingDismiss = false);
  }

  void _delta(double pixels) {
    debugPrint('SHEET_PROBE overlay delta=$pixels dragging=$_dragging enabled=${widget.dragEnabled} raw=$_raw extent=$_extent');
    if (!_dragging || !_canDrag()) return;
    _raw -= pixels / _extent;
    _motion.value = SteriaMotion.rubberBand(_raw, 1);
  }

  void _end(double velocity) {
    if (!_dragging || !_canDrag()) return;
    final destination = steriaModalDestinationForPixels(
      (1 - _motion.value) * _extent, velocity, _extent,
    );
    _settle(
      open: destination == SteriaSheetDetent.full,
      velocity: -velocity / _extent,
      fling: velocity.abs() > 60,
    );
  }

  void _cancel() {
    if (_dragging) _settle(open: true);
  }

  void _settle({required bool open, double velocity = 0, bool fling = false}) {
    if (!mounted || _closed) return;
    _stop();
    final revision = _revision;
    final target = open ? 1.0 : 0.0;
    setState(() {
      _dragging = false;
      _settlingDismiss = !open;
    });
    void finish() {
      if (!mounted || _closed || _dragging || revision != _revision) return;
      _limit?.cancel();
      _motion.value = target;
      if (!open) {
        _closed = true;
        widget.onDismissed();
      }
    }
    if (SteriaMotion.reduced(context) || (_motion.value - target).abs() < .001) {
      finish();
      return;
    }
    final animation = fling
        ? _motion.animateWith(SpringSimulation(
            SteriaMotion.flingSpring, _motion.value, target,
            velocity.clamp(-8.0, 8.0).toDouble(),
          ))
        : _motion.animateTo(
            target, duration: SteriaMotion.transition, curve: SteriaMotion.curve,
          );
    _limit = Timer(const Duration(milliseconds: 500), finish);
    animation.orCancel.then<void>((_) => finish(), onError: (_) {});
  }

  @override
  void dispose() {
    _limit?.cancel();
    _revision++;
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: SteriaMotion.reduced(context) ? 0 : widget.horizontalOffset),
    duration: widget.horizontalDragging ? Duration.zero : SteriaMotion.movement(context, SteriaMotion.pressOut),
    curve: SteriaMotion.curve,
    child: KeyedSubtree(key: _surface, child: widget.builder(context, _driver)),
    builder: (context, horizontal, child) => AnimatedBuilder(
      animation: _motion,
      child: child,
      builder: (_, surface) => Transform.translate(
        key: widget.offsetKey,
        offset: Offset(horizontal, (1 - _motion.value) * _extent),
        child: surface,
      ),
    ),
  );
}
