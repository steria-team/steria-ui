import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';

import 'steria_motion.dart';

/// One physical position for the tab selection and the page strip.
///
/// Indices are visual slots, not NavigatorBloc destination IDs. A gesture only
/// previews this position; a completed tap or release commits [selectedIndex].
class SteriaTabMotionController extends ChangeNotifier {
  SteriaTabMotionController({
    required TickerProvider vsync,
    required int count,
    int index = 0,
  }) : assert(count > 0),
       assert(index >= 0 && index < count),
       _count = count,
       _selectedIndex = index {
    _animation =
        AnimationController.unbounded(vsync: vsync, value: index.toDouble())
          ..addListener(_changed)
          ..addStatusListener(_statusChanged);
  }

  static const duration = Duration(milliseconds: 260);
  late final AnimationController _animation;
  int _count;
  int _selectedIndex;
  bool _reduced = false;
  bool _dragging = false;
  bool _batching = false;
  double _rawPosition = 0;

  double get value => _animation.value;
  double get velocity => _animation.velocity;
  int get count => _count;
  int get selectedIndex => _selectedIndex;
  int get nearestIndex => value.round().clamp(0, _count - 1).toInt();
  bool get isDragging => _dragging;
  bool get isAnimating => _animation.isAnimating;
  bool get settled =>
      !_dragging && !isAnimating && (value - _selectedIndex).abs() < .0001;

  void _changed() {
    if (!_batching) notifyListeners();
  }

  void _statusChanged(AnimationStatus status) => _changed();

  void _batch(VoidCallback change) {
    _batching = true;
    try {
      change();
    } finally {
      _batching = false;
    }
    notifyListeners();
  }

  /// Synchronize external navigation, visible slots and effective motion policy.
  /// A changed slot count retires an interrupted gesture atomically.
  void sync({required int index, required int count, required bool reduced}) {
    assert(count > 0);
    assert(index >= 0 && index < count);
    if (count != _count) {
      _batch(() {
        _count = count;
        _selectedIndex = index;
        _reduced = reduced;
        _dragging = false;
        _animation.stop();
        _animation.value = index.toDouble();
        _rawPosition = value;
      });
      return;
    }
    final policyChanged = _reduced != reduced;
    _reduced = reduced;
    if (index != _selectedIndex) {
      select(index);
    } else if (policyChanged && reduced && !_dragging) {
      _settle();
    }
  }

  /// Commit immediately, then settle from the actual current paint position.
  void select(int index) {
    assert(index >= 0 && index < _count);
    _selectedIndex = index;
    _dragging = false;
    _settle();
  }

  void _settle() {
    _batch(() {
      _animation.stop();
      final target = _selectedIndex.toDouble();
      if (_reduced || (value - target).abs() < .0001) {
        _animation.value = target;
      } else {
        _animation.animateTo(
          target,
          duration: duration,
          curve: SteriaMotion.curve,
        );
      }
    });
  }

  /// Catch the moving selection under a new press without moving it a pixel.
  void catchMotion() {
    if (!isAnimating) return;
    _animation.stop();
    notifyListeners();
  }

  void beginDrag() {
    _batch(() {
      _animation.stop();
      _rawPosition = value;
      _dragging = true;
    });
  }

  /// Direct manipulation remains available with Reduce Motion enabled.
  void dragBy(double delta) {
    if (!_dragging) return;
    _rawPosition += delta;
    _animation.value = _rawPosition
        .clamp(0.0, (_count - 1).toDouble())
        .toDouble();
  }

  int endDrag(double velocity) {
    if (!_dragging) return _selectedIndex;
    final next = SteriaMotion.tabDestination(
      _rawPosition,
      _reduced ? 0 : velocity,
      _count,
    );
    select(next);
    return next;
  }

  /// Also resumes a caught transition whose press never became a tap or drag.
  void cancelDrag() {
    _dragging = false;
    _settle();
  }

  @override
  void dispose() {
    _animation.removeListener(_changed);
    _animation.removeStatusListener(_statusChanged);
    _animation.dispose();
    super.dispose();
  }
}
