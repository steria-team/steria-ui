import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'glass_surface.dart';
import 'glass_theme.dart';

class GlassTab {
  const GlassTab(this.icon, this.selectedIcon, this.label);

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Floating capsule of tabs. The selection moves on a spring, stretches like
/// a drop on the way, and can be dragged between the tabs.
class GlassTabBar extends StatefulWidget {
  const GlassTabBar({
    super.key,
    required this.tabs,
    required this.index,
    required this.onChanged,
  });

  static const height = 64.0;

  /// Distance from the edges of the screen, where it has no safe area.
  static const margin = EdgeInsets.fromLTRB(20, 0, 20, 14);

  final List<GlassTab> tabs;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  State<GlassTabBar> createState() => _GlassTabBarState();
}

class _GlassTabBarState extends State<GlassTabBar>
    with SingleTickerProviderStateMixin {
  static const _height = GlassTabBar.height;
  static const _inset = 4.0;

  /// Position of the selection, measured in tabs.
  late final _position = AnimationController.unbounded(
    vsync: this,
    value: widget.index.toDouble(),
  );
  bool _dragging = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.stop();
      if (!_dragging) _position.value = widget.index.toDouble();
    }
  }

  @override
  void didUpdateWidget(GlassTabBar old) {
    super.didUpdateWidget(old);
    if (old.tabs.length != widget.tabs.length) {
      // The same destination now has a different physical slot. Do not
      // animate from an out-of-range slot or keep an obsolete drag alive.
      _dragging = false;
      _position.stop();
      _position.value = widget.index.toDouble();
    } else if (old.index != widget.index) {
      _settle(widget.index);
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  void _settle(int index) {
    final target = index.toDouble();
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.value = target;
    } else {
      _position.animateWith(
        SpringSimulation(
          GlassMotion.spring,
          _position.value,
          target,
          _position.velocity,
          snapToEnd: true,
        ),
      );
    }
  }

  void _dragTo(double dx, double tabWidth) {
    _position.value = (dx / tabWidth - 0.5).clamp(
      0.0,
      widget.tabs.length - 1.0,
    );
  }

  void _endDrag() {
    if (!_dragging) return;
    setState(() => _dragging = false);
    final index = _position.value.round();
    _settle(index);
    if (index != widget.index) widget.onChanged(index);
  }

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: GlassSurface(
        radius: _height / 2,
        child: SizedBox(
          height: _height,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final tabWidth = constraints.maxWidth / widget.tabs.length;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (details) {
                  setState(() => _dragging = true);
                  _dragTo(details.localPosition.dx, tabWidth);
                },
                onHorizontalDragUpdate: (details) {
                  if (_dragging) _dragTo(details.localPosition.dx, tabWidth);
                },
                onHorizontalDragEnd: (_) => _endDrag(),
                onHorizontalDragCancel: () {
                  if (_dragging) _endDrag();
                },
                child: AnimatedBuilder(
                  animation: _position,
                  builder: (context, _) => Stack(
                    children: [
                      _selection(colors, tabWidth, constraints.maxWidth),
                      Row(
                        children: [
                          for (var i = 0; i < widget.tabs.length; i++)
                            Expanded(child: _tab(colors, i)),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _selection(GlassColors colors, double tabWidth, double barWidth) {
    final speed = _dragging ? 0.0 : _position.velocity.abs();
    final stretch = math.min(speed * 0.035, 0.3);
    final width = (tabWidth - 2 * _inset) * (1 + stretch);
    final height = (_height - 2 * _inset) * (1 - stretch * 0.4);
    final center =
        (_position.value.clamp(0.0, widget.tabs.length - 1.0) + 0.5) * tabWidth;
    // The spring may overshoot; the drop flattens against the wall instead.
    final left = math.max(_inset, center - width / 2);
    final right = math.min(barWidth - _inset, center + width / 2);
    return Positioned(
      left: left,
      top: (_height - height) / 2,
      width: right - left,
      height: height,
      child: AnimatedScale(
        scale: _dragging && !MediaQuery.disableAnimationsOf(context) ? 1.06 : 1,
        duration: GlassMotion.of(context, 200),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.fill,
            borderRadius: BorderRadius.circular(height / 2),
          ),
        ),
      ),
    );
  }

  Widget _tab(GlassColors colors, int i) {
    final tab = widget.tabs[i];
    final nearness = (1 - (_position.value - i).abs()).clamp(0.0, 1.0);
    final color = Color.lerp(colors.label, colors.accent, nearness)!;
    return Semantics(
      button: true,
      selected: i == widget.index,
      child: InkWell(
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        borderRadius: BorderRadius.circular(_height / 2),
        onTap: () => widget.onChanged(i),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Transform.scale(
              scale: MediaQuery.disableAnimationsOf(context)
                  ? 1
                  : 1 + 0.05 * nearness,
              child: Icon(
                nearness > 0.5 ? tab.selectedIcon : tab.icon,
                color: color,
                size: 25,
              ),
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
    );
  }
}
