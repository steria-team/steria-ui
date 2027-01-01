import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:steriaf/ui/widgets/steria_motion.dart';
import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'package:steriaf/ui/widgets/steria_tab_icon.dart';
import 'package:steriaf/ui/widgets/steria_tab_motion.dart';

import 'glass_surface.dart';
import 'glass_theme.dart';

class GlassTab {
  const GlassTab(this.icon, this.selectedIcon, this.label, {this.iconKind});
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final SteriaTabIconKind? iconKind;
}

/// Floating navigation sharing its physical position with the page strip.
/// Taps commit immediately; drags preview until the primary pointer releases.
class GlassTabBar extends StatefulWidget {
  const GlassTabBar({
    super.key,
    required this.tabs,
    required this.index,
    required this.onChanged,
    this.controller,
  });
  static const height = 64.0;
  static const margin = EdgeInsets.fromLTRB(20, 0, 20, 14);
  final List<GlassTab> tabs;
  final int index;
  final ValueChanged<int> onChanged;
  final SteriaTabMotionController? controller;
  @override
  State<GlassTabBar> createState() => _GlassTabBarState();
}

class _GlassTabBarState extends State<GlassTabBar>
    with TickerProviderStateMixin {
  static const _height = GlassTabBar.height;
  static const _inset = 4.0;
  late SteriaTabMotionController _motion;
  late bool _ownsMotion;
  late final _visual = ValueNotifier((
    selected: widget.index,
    nearest: widget.index,
    replay: 0,
  ));
  int _replay = 0;
  int? _pointer;
  final _otherPointers = <int>{};
  bool _resolved = true, _cancelled = false, _suppressTap = false;
  bool _listeningForGestureKeys = false;
  Offset _origin = Offset.zero, _last = Offset.zero;
  VelocityTracker? _velocity;

  @override
  void initState() {
    super.initState();
    _bindMotion();
  }

  void _bindMotion() {
    _ownsMotion = widget.controller == null;
    _motion =
        widget.controller ??
        SteriaTabMotionController(
          vsync: this,
          count: widget.tabs.length,
          index: widget.index,
        );
    _motion.addListener(_motionChanged);
  }

  void _motionChanged() {
    _visual.value = (
      selected: _motion.selectedIndex,
      nearest: _motion.nearestIndex,
      replay: _replay,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion.sync(
      index: _motion.selectedIndex,
      count: widget.tabs.length,
      reduced: SteriaMotion.reduced(context),
    );
  }

  @override
  void didUpdateWidget(covariant GlassTabBar old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      _motion.removeListener(_motionChanged);
      if (_ownsMotion) _motion.dispose();
      _bindMotion();
    }
    if (old.tabs.length != widget.tabs.length) _retirePointer();
    if (old.index != widget.index ||
        old.tabs.length != widget.tabs.length ||
        old.controller != widget.controller) {
      _motion.sync(
        index: widget.index,
        count: widget.tabs.length,
        reduced: SteriaMotion.reduced(context),
      );
      _motionChanged();
    }
  }

  @override
  void dispose() {
    _stopGestureKeys();
    _motion.removeListener(_motionChanged);
    if (_ownsMotion) _motion.dispose();
    _visual.dispose();
    super.dispose();
  }

  void _retirePointer() {
    // A topology change invalidates the pending tap as well as its preview.
    // Keep tracking the old pointer until release so keyboard input recovers.
    _velocity = null;
    _resolved = true;
    _cancelled = true;
    _suppressTap = _pointer != null || _otherPointers.isNotEmpty;
    _stopGestureKeys();
  }

  void _choose(int index) {
    if (_suppressTap) return;
    _resolved = true;
    if (index == _motion.selectedIndex) _replay++;
    _motion.select(index);
    widget.onChanged(index);
  }

  void _pointerDown(PointerDownEvent event) {
    if (event.buttons != kPrimaryButton) return;
    if (_pointer != null) {
      _otherPointers.add(event.pointer);
      _suppressTap = true;
      return;
    }
    _pointer = event.pointer;
    _listenForGestureKeys();
    _resolved = false;
    _cancelled = false;
    _suppressTap = _otherPointers.isNotEmpty;
    _origin = _last = event.position;
    _velocity = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
    _motion.catchMotion();
  }

  void _pointerMove(PointerMoveEvent event, double tabWidth) {
    if (_pointer != event.pointer || _cancelled) return;
    _velocity?.addPosition(event.timeStamp, event.position);
    final displacement = event.position - _origin;
    if (!_motion.isDragging) {
      if (displacement.distance <= kTouchSlop) return;
      if (displacement.dy.abs() > displacement.dx.abs()) {
        _cancel();
        return;
      }
      _suppressTap = true;
      _motion.beginDrag();
      _motion.dragBy(displacement.dx / tabWidth);
    } else {
      _motion.dragBy((event.position.dx - _last.dx) / tabWidth);
    }
    _last = event.position;
  }

  void _cancel() {
    _stopGestureKeys();
    _cancelled = true;
    _resolved = true;
    _suppressTap = true;
    _motion.cancelDrag();
  }

  // Escape belongs to the held pointer gesture even when keyboard focus is
  // still in Search. Do not move focus merely to catch a tap or drag.
  void _listenForGestureKeys() {
    if (_listeningForGestureKeys) return;
    _listeningForGestureKeys = true;
    HardwareKeyboard.instance.addHandler(_gestureKey);
  }

  void _stopGestureKeys() {
    if (!_listeningForGestureKeys) return;
    _listeningForGestureKeys = false;
    HardwareKeyboard.instance.removeHandler(_gestureKey);
  }

  bool _gestureKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        _pointer == null ||
        _cancelled)
      return false;
    _cancel();
    return true;
  }

  void _pointerEnded(
    PointerEvent event,
    double tabWidth, {
    bool cancelled = false,
  }) {
    if (_otherPointers.remove(event.pointer)) {
      _releaseSuppression();
      return;
    }
    if (_pointer != event.pointer) return;
    _stopGestureKeys();
    if (cancelled) {
      _cancel();
    } else if (_motion.isDragging) {
      _velocity?.addPosition(event.timeStamp, event.position);
      final previous = _motion.selectedIndex;
      _resolved = true;
      final target = _motion.endDrag(
        (_velocity?.getVelocity().pixelsPerSecond.dx ?? 0) / tabWidth,
      );
      if (target != previous) widget.onChanged(target);
    }
    _pointer = null;
    _velocity = null;
    // The child recognizer resolves its tap before this next frame. An
    // unclaimed press resumes the caught transition; cancellation never taps.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pointer != null) return;
      if (!_resolved) {
        _resolved = true;
        _motion.cancelDrag();
      }
      if (_otherPointers.isEmpty) _suppressTap = false;
    });
  }

  void _releaseSuppression() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pointer == null && _otherPointers.isEmpty)
        _suppressTap = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: SizedBox(
        height: _height,
        child: Stack(
          children: [
            const Positioned.fill(
              child: GlassSurface(
                radius: _height / 2,
                child: SizedBox.expand(),
              ),
            ),
            Positioned.fill(
              child: RepaintBoundary(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final tabWidth = constraints.maxWidth / widget.tabs.length;
                    return Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerDown: _pointerDown,
                      onPointerMove: (event) => _pointerMove(event, tabWidth),
                      onPointerUp: (event) => _pointerEnded(event, tabWidth),
                      onPointerCancel: (event) =>
                          _pointerEnded(event, tabWidth, cancelled: true),
                      child: Stack(
                        children: [
                          _selection(colors, tabWidth),
                          Row(
                            children: [
                              for (var i = 0; i < widget.tabs.length; i++)
                                Expanded(child: _tab(colors, i)),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _selection(GlassColors colors, double tabWidth) {
    return Positioned(
      left: _inset,
      top: _inset,
      width: tabWidth - 2 * _inset,
      height: _height - 2 * _inset,
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _motion,
          child: RepaintBoundary(
            child: DecoratedBox(
              key: const ValueKey('glass-tab-selection'),
              decoration: BoxDecoration(
                color: colors.fill,
                borderRadius: BorderRadius.circular(28),
              ),
            ),
          ),
          builder: (_, child) => Transform.translate(
            offset: Offset(_motion.value * tabWidth, 0),
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _tab(GlassColors colors, int i) {
    final tab = widget.tabs[i];
    return ValueListenableBuilder(
      valueListenable: _visual,
      builder: (context, visual, _) {
        final highlighted = visual.nearest == i;
        final selected = visual.selected == i;
        final color = highlighted ? colors.accent : colors.label;
        return SteriaPressable(
          semanticSelected: selected,
          label: tab.label,
          highlight: true,
          scale: .95,
          onTap: () => _choose(i),
          child: ExcludeSemantics(
            child: SizedBox(
              height: _height,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (tab.iconKind case final kind?)
                    SteriaTabIcon(
                      kind: kind,
                      selected: selected,
                      color: color,
                      replayToken: selected ? visual.replay : 0,
                    )
                  else
                    Icon(
                      highlighted ? tab.selectedIcon : tab.icon,
                      color: color,
                      size: 25,
                    ),
                  const SizedBox(height: 2),
                  Text(
                    tab.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
