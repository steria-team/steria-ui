import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:steriaf/ui/widgets/steria_motion.dart';
import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'glass_surface.dart';
import 'glass_theme.dart';

class GlassTab {
  const GlassTab(this.icon, this.selectedIcon, this.label);
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Floating, fixed navigation. The selection is interactive from its current
/// position; a tap commits immediately, a drag commits only on release.
class GlassTabBar extends StatefulWidget {
  const GlassTabBar({super.key, required this.tabs, required this.index, required this.onChanged});
  static const height = 64.0;
  static const margin = EdgeInsets.fromLTRB(20, 0, 20, 14);
  final List<GlassTab> tabs;
  final int index;
  final ValueChanged<int> onChanged;
  @override
  State<GlassTabBar> createState() => _GlassTabBarState();
}

class _GlassTabBarState extends State<GlassTabBar> with SingleTickerProviderStateMixin {
  static const _height = GlassTabBar.height;
  static const _inset = 4.0;
  late final _position = AnimationController.unbounded(vsync: this, value: widget.index.toDouble());
  bool _dragging = false, _resolved = true;
  int? _pointer, _target;
  double _rawPosition = 0;
  double get _max => (widget.tabs.length - 1).toDouble();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (SteriaMotion.reduced(context) && !_dragging) {
      _position.stop();
      _position.value = widget.index.toDouble();
      _target = null;
    }
  }
  @override
  void didUpdateWidget(covariant GlassTabBar old) {
    super.didUpdateWidget(old);
    if (old.tabs.length != widget.tabs.length) {
      _dragging = false; _resolved = true; _pointer = null; _target = null;
      _position.stop(); _position.value = widget.index.toDouble();
    } else if (old.index != widget.index && _target != widget.index) {
      _settle(widget.index);
    }
  }
  @override
  void dispose() { _position.dispose(); super.dispose(); }

  void _settle(int index, {double velocity = 0, bool fling = false}) {
    final target = index.toDouble();
    _target = index;
    _position.stop();
    if (SteriaMotion.reduced(context)) {
      _position.value = target;
    } else if (fling) {
      _position.animateWith(SpringSimulation(SteriaMotion.flingSpring,
          _position.value, target, velocity.clamp(-8.0, 8.0).toDouble(),
          snapToEnd: true, tolerance: const Tolerance(distance: .008, velocity: .08)));
    } else {
      _position.animateTo(target, duration: SteriaMotion.tapSettle, curve: SteriaMotion.curve);
    }
  }
  void _choose(int index) {
    _resolved = true;
    _settle(index);
    // Same tab is an explicit reselection (the shell scrolls Search/Settings).
    widget.onChanged(index);
  }
  void _pointerDown(PointerDownEvent event) {
    if (_pointer != null || event.buttons != kPrimaryButton) return;
    _pointer = event.pointer;
    _resolved = false;
    _target = null;
    _position.stop(); // catch the moving pill where it is, never jump
    _rawPosition = _position.value;
  }
  void _pointerEnded(PointerEvent event) {
    if (_pointer != event.pointer) return;
    _pointer = null;
    // The child tap and the horizontal recognizer both resolve before the
    // next frame. An unclaimed or cancelled touch returns to the current tab.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pointer == null && !_resolved && !_dragging) {
        _resolved = true;
        _settle(widget.index);
      }
    });
  }
  void _endDrag(double velocity) {
    if (!_dragging) return;
    setState(() => _dragging = false);
    _resolved = true;
    final index = SteriaMotion.tabDestination(_rawPosition, velocity, widget.tabs.length);
    _settle(index, velocity: velocity, fling: velocity.abs() > .35);
    if (index != widget.index) widget.onChanged(index);
  }
  void _cancelDrag() {
    if (!_dragging) return;
    setState(() => _dragging = false);
    _resolved = true;
    _settle(widget.index);
  }

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: GlassSurface(radius: _height / 2, child: SizedBox(height: _height,
        child: LayoutBuilder(builder: (context, constraints) {
          final tabWidth = constraints.maxWidth / widget.tabs.length;
          return Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: _pointerDown,
            onPointerUp: _pointerEnded,
            onPointerCancel: (event) {
              if (_pointer == event.pointer) {
                _cancelDrag();
                _resolved = true;
                _settle(widget.index);
                _pointer = null;
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onHorizontalDragStart: (_) {
                _position.stop();
                _rawPosition = _position.value;
                setState(() => _dragging = true);
              },
              onHorizontalDragUpdate: (details) {
                if (!_dragging) return;
                _rawPosition += details.delta.dx / tabWidth;
                _position.value = SteriaMotion.rubberBand(_rawPosition, _max);
              },
              onHorizontalDragEnd: (details) => _endDrag((details.primaryVelocity ?? 0) / tabWidth),
              onHorizontalDragCancel: _cancelDrag,
              child: Stack(children: [
                AnimatedBuilder(animation: _position, builder: (_, _) =>
                    _selection(colors, tabWidth, constraints.maxWidth)),
                Row(children: [for (var i = 0; i < widget.tabs.length; i++) Expanded(child: _tab(colors, i))]),
              ]),
            ),
          );
        }),
      )),
    );
  }
  Widget _selection(GlassColors colors, double tabWidth, double barWidth) {
    final reduced = SteriaMotion.reduced(context);
    final speed = _dragging || reduced ? 0.0 : _position.velocity.abs();
    final stretch = math.min(speed * .025, .18);
    final width = (tabWidth - 2 * _inset) * (1 + stretch);
    final height = (_height - 2 * _inset) * (1 - stretch * .35);
    final center = (_position.value + .5) * tabWidth;
    // Visible edge compresses gently; a raw negative position is not a new tab.
    final left = math.max(_inset, center - width / 2);
    final right = math.min(barWidth - _inset, center + width / 2);
    return Positioned(left: left, top: (_height-height)/2, width: math.max(1.0,right-left), height:height,
      child: DecoratedBox(key: const ValueKey('glass-tab-selection'), decoration: BoxDecoration(
        color: colors.fill, borderRadius: BorderRadius.circular(height/2),
      )),
    );
  }
  Widget _tab(GlassColors colors, int i) {
    final tab = widget.tabs[i];
    return Semantics(selected: i == widget.index, child: SteriaPressable(
      label: tab.label, highlight: true, scale: .95,
      onTap: () => _choose(i),
      child: ExcludeSemantics(child: SizedBox(height: _height, child: AnimatedBuilder(
        animation: _position,
        builder: (context, _) {
          final nearness = (1-(_position.value-i).abs()).clamp(0.0,1.0);
          final color = Color.lerp(colors.label,colors.accent,nearness)!;
          return Column(mainAxisAlignment: MainAxisAlignment.center,children: [
            Icon(nearness>.5?tab.selectedIcon:tab.icon,color:color,size:25),
            const SizedBox(height:2),
            Text(tab.label,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:color,fontSize:11,fontWeight:FontWeight.w600)),
          ]);
        },
      ))),
    ));
  }
}
