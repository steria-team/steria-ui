import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

import 'building_sheet_controls.dart';
import 'press_feedback.dart';
import 'steria_motion.dart';
import 'steria_sheet_layout.dart';
export 'steria_sheet_layout.dart';

double _fraction(SteriaSheetDetent detent) => switch (detent) {
  SteriaSheetDetent.closed => 0,
  SteriaSheetDetent.compact => .12,
  SteriaSheetDetent.medium => .5,
  SteriaSheetDetent.full => 1,
};

/// Requested detent and actual visible extent are separate. A map can keep a
/// single controller while replacing its selected building and observe the
/// actual extent without replacing its camera or opening routes.
class SteriaSheetController extends ChangeNotifier {
  SteriaSheetDetent _detent = SteriaSheetDetent.closed;
  final _height = ValueNotifier<double>(0);
  double _velocity = 0;
  bool _fling = false;

  SteriaSheetDetent get detent => _detent;
  double get heightFraction => _height.value;
  ValueListenable<double> get height => _height;
  bool get isOpen => _detent != SteriaSheetDetent.closed || heightFraction > 0;

  void showCompact() => _request(SteriaSheetDetent.compact);
  void showMedium() => _request(SteriaSheetDetent.medium);
  void showHalf() => showMedium();
  void showFull() => _request(SteriaSheetDetent.full);
  void dismiss() => _request(SteriaSheetDetent.closed);
  void toggle() => _request(
    _detent == SteriaSheetDetent.full
        ? SteriaSheetDetent.half
        : SteriaSheetDetent.full,
  );

  void _request(
    SteriaSheetDetent detent, {
    double velocity = 0,
    bool fling = false,
  }) {
    _detent = detent;
    _velocity = velocity;
    _fling = fling;
    notifyListeners();
  }

  void _report(double fraction) {
    final value = fraction.clamp(0.0, 1.0).toDouble();
    if ((_height.value - value).abs() > .0001) _height.value = value;
  }

  @override
  void dispose() {
    _height.dispose();
    super.dispose();
  }
}

/// Resolve the destination by the release position *and* velocity in
/// fractions of the sheet viewport per second. The projection is shared with
/// the tab physics. A flick can skip a detent, a small release cannot.
SteriaSheetDetent steriaSheetDestination(
  double position,
  double velocity, {
  bool singleHeight = false,
}) {
  final projected =
      position + velocity.clamp(-8.0, 8.0).toDouble() * .17;
  if (singleHeight) {
    return projected < .5 ? SteriaSheetDetent.closed : SteriaSheetDetent.full;
  }
  return const [SteriaSheetDetent.closed, SteriaSheetDetent.medium, SteriaSheetDetent.full][
    (projected * 2).round().clamp(0, 2).toInt()
  ];
}

/// The same close decision for every one-height sheet. Long evidence or
/// announcement sheets should not require dragging half the visible screen:
/// cap the physical decision range at 200pt, while projecting the measured
/// release velocity in the same units. Movement remains actual sheet pixels.
SteriaSheetDetent steriaModalDestinationForPixels(
  double displacement,
  double downwardVelocity,
  double travelExtent,
) {
  final decisionExtent = math.min(math.max(1.0, travelExtent), 200.0);
  return steriaSheetDestination(
    1 - displacement / decisionExtent,
    -downwardVelocity / decisionExtent,
    singleHeight: true,
  );
}

/// Non-modal panel. Place inside a Positioned.fill in the map's Stack. Only
/// the actual panel receives pointer hits; the exposed map stays interactive.
/// The caller owns the exact selected ID and can replace header/content
/// in place. The builder's scrollable uses the supplied controller.
class SteriaSheetHost extends StatefulWidget {
  const SteriaSheetHost({
    super.key,
    required this.controller,
    required this.maxHeight,
    required this.builder,
    this.bottomInset = 0,
    this.header,
    this.onDismissed,
    this.contentIdentity,
    this.layout,
    this.onSettled,
    this.footer,
    this.cityMockup = false,
    this.cityBodyTop = citySheetBodyTop,
    this.buildingMockup = false,
    this.gripOverPhoto = true,
    this.panelColor,
    this.onMoving, this.onBack, this.atTopOverride,
    this.autoFocus = true,
    this.closeLabel = 'Закрыть',
    this.expandLabel = 'Развернуть шторку',
    this.collapseLabel = 'Свернуть шторку',
  });

  final SteriaSheetController controller;
  /// Available panel height, excluding bottomInset.
  final double maxHeight, bottomInset;
  final Widget? header;
  final Widget Function(BuildContext, ScrollController) builder;
  final VoidCallback? onDismissed;
  final ValueChanged<SteriaSheetDetent>? onSettled;
  final SteriaSheetLayout? layout;
  final Widget? footer;
  /// City mockup uses a visually small capsule with independent real targets.
  final bool cityMockup, buildingMockup;
  /// Place cards use the building detents but have a solid header.
  final bool gripOverPhoto;
  /// Search with an external editor keeps its own keyboard focus.
  final bool autoFocus;
  /// Inset below the grip for sheets with their own navigation row.
  final double cityBodyTop;
  /// Standalone lists can keep an opaque reading surface in both positions.
  /// The map card and city sheet retain their own transition and materials.
  final Color? panelColor;
  final VoidCallback? onMoving;
  final bool Function()? onBack, atTopOverride;
  final Object? contentIdentity;
  final String closeLabel, expandLabel, collapseLabel;

  @override
  State<SteriaSheetHost> createState() => _SteriaSheetHostState();
}

class _SteriaSheetHostState extends State<SteriaSheetHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion;
  final _scroll = ScrollController();
  Timer? _settleLimit;
  double _raw = 0;
  bool _dragging = false, _wasOpen = false;
  SteriaSheetDetent _beforeDrag = SteriaSheetDetent.closed;
  int _settleGeneration = 0;
  SteriaSheetDetent? _lastSettled;
  bool _buildingNeedsSettle=false;
  SteriaSheetDetent get _target => widget.layout?.resolve(widget.controller.detent) ?? widget.controller.detent;
  double _position(SteriaSheetDetent detent) => widget.layout?.fraction(detent) ?? _fraction(detent);

  @override
  void initState() {
    super.initState();
    // A controller can be requested before the widget is mounted.
    _motion = AnimationController.unbounded(vsync: this, value: 0)
      ..addListener(_tick);
    widget.controller.addListener(_requested);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _requested();
    });
  }

  @override
  void didUpdateWidget(covariant SteriaSheetHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_requested);
      widget.controller.addListener(_requested);
      _requested();
    }
    if (oldWidget.layout?.available != widget.layout?.available ||
        oldWidget.layout?.compactEdge != widget.layout?.compactEdge ||
        oldWidget.layout?.mediumEdge != widget.layout?.mediumEdge) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && !_dragging) _requested(); });
    }
    if (oldWidget.contentIdentity != widget.contentIdentity) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
      });
    }
  }

  @override
  void dispose() {
    _settleLimit?.cancel();
    widget.controller.removeListener(_requested);
    _motion.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _tick() {
    // The value is already read by AnimatedBuilder; only the small panel
    // extent changes. Camera data and the map are not rebuilt here.
    final value = _motion.value;
    widget.controller._report(value);
    if (value > .001) _wasOpen = true;
  }

  void _stop() {
    _settleGeneration++;
    _settleLimit?.cancel();
    _motion.stop();
  }

  void _finish(SteriaSheetDetent target) {
    if (!mounted || _dragging || _target != target) return;
    _stop();
    _motion.value = _position(target);
    if (_lastSettled != target || widget.buildingMockup && _buildingNeedsSettle) {
      final generation = _settleGeneration;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && generation == _settleGeneration && !_dragging && _target == target &&
            (_motion.value - _position(target)).abs() < .001) {
          _lastSettled = target;
          _buildingNeedsSettle=false;
          widget.onSettled?.call(target);
        }
      });
      if(widget.buildingMockup)WidgetsBinding.instance.ensureVisualUpdate();
    }
    if (target == SteriaSheetDetent.closed && _wasOpen) {
      _wasOpen = false;
      // Deliver once, only after the panel has actually gone away. A new
      // open request that interrupts the closing motion wins.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.controller.detent == SteriaSheetDetent.closed &&
            _motion.value <= .001) widget.onDismissed?.call();
      });
      if(widget.buildingMockup)WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  void _requested() {
    if (!mounted) return;
    _stop();
    _dragging = false;
    final target = _target;
    // The previous physical position remains the drag origin, but its
    // admission is invalid as soon as a building requests another detent.
    // Reopening an exact cached building can skip the intermediate settle.
    if(widget.buildingMockup && _lastSettled!=target)_buildingNeedsSettle=true;
    final end = _position(target);
    if (target != SteriaSheetDetent.closed) _wasOpen = true;
    if (SteriaMotion.reduced(context) || (_motion.value - end).abs() < .001) {
      _finish(target);
      return;
    }
    // The open/close motion is catchable. A release continues with the
    // measured velocity, while a button/tap never introduces an overshoot.
    final animation = widget.controller._fling
        ? _motion.animateWith(SpringSimulation(
            SteriaMotion.flingSpring, _motion.value, end,
            widget.controller._velocity.clamp(-8.0, 8.0).toDouble(),
          ))
        : _motion.animateTo(
            end, duration: SteriaMotion.transition, curve: SteriaMotion.curve,
          );
    _settleLimit = Timer(const Duration(milliseconds: 500), () => _finish(target));
    animation.orCancel.then<void>((_) => _finish(target), onError: (_) {});
  }

  bool _catch() {
    if (!_motion.isAnimating) return false;
    _stop();
    if(widget.buildingMockup)_buildingNeedsSettle=true;
    widget.onMoving?.call();
    return true;
  }

  void _resume() {
    if (!_dragging) _requested();
  }

  void _startDrag() {
    _beforeDrag = widget.layout == null ? widget.controller.detent : _lastSettled ?? _target;
    if(widget.buildingMockup){_buildingNeedsSettle=true;widget.onMoving?.call();}
    _stop();
    _raw = _motion.value;
    _dragging = true;
  }

  void _moveDrag(double delta) {
    if (!_dragging || widget.maxHeight <= 0) return;
    _raw -= delta / widget.maxHeight;
    // Inside the range the panel follows the pointer exactly. Overscroll
    // is resisted at both limits; it never grows the layout past the map.
    _motion.value = SteriaMotion.rubberBand(_raw, 1);
  }

  void _endDrag(double pixelsPerSecond) {
    if (!_dragging) return;
    _dragging = false;
    final velocity = widget.maxHeight <= 0 ? 0.0 : -pixelsPerSecond / widget.maxHeight;
    widget.controller._request(
      widget.layout?.destination(_motion.value, velocity, _beforeDrag) ??
          steriaSheetDestination(_motion.value, velocity),
      velocity: velocity, fling: velocity.abs() > .1,
    );
  }

  void _cancelDrag() {
    if (!_dragging) return;
    _dragging = false;
    widget.controller._request(_beforeDrag);
  }

  void _back(){if(widget.onBack?.call()!=true)widget.controller.dismiss();}

  Widget _panel(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) => _SheetFocus(
      detent: widget.controller.detent,
      autoFocus: widget.autoFocus,
      onClose: _back,
      child: _SheetSurface(
        transparent: widget.layout != null,
        // A sheet with a layout of its own needs no measured height: a
        // LayoutBuilder would build its whole content anew in every frame of
        // the movement.
        child: _mock ? _content(context, BoxConstraints(maxHeight: widget.maxHeight))
          : LayoutBuilder(builder: _content),
      ),
    ),
  );

  bool get _mock => widget.cityMockup || widget.buildingMockup;
  /// The building sheet keeps no room for a silent close action beside its grip:
  /// a tap next to the bar belongs to the name or the picture below it.
  double get _gripWidth => widget.cityMockup ? 176 : 108;
  double get _gripSlop => widget.cityMockup ? steriaCapsuleGripSlop : buildingCapsuleGripSlop;

  Widget _content(BuildContext context, BoxConstraints bounds) {
          final buildingFull = widget.buildingMockup && _target == SteriaSheetDetent.full;
          final header = _SheetHeader(
            onClose: _back,
            handleHeight: _mock ? 44 : widget.layout == null ? 46 : 28,
            // The bar of the capsule lies inside the glass, below the part of
            // the grip that only widens the target above it.
            barAlignment: !_mock ? const AlwaysStoppedAnimation(Alignment.center)
                : Animation.fromValueListenable(widget.controller.height).drive(
                    Animatable.fromCallback((extent) {
                      final short = widget.layout?.tabVisibility(extent) ?? 0;
                      return Alignment(0, widget.cityMockup ? -.6 + .8 * short : (widget.gripOverPhoto ? -.2 : -.6) * (1 - short));
                    })),
            barOverPicture: !widget.buildingMockup ? null
                : Animation.fromValueListenable(widget.controller.height).drive(
                    Animatable.fromCallback((extent) => (
                      picture: widget.gripOverPhoto ? 1 - (widget.layout?.tabVisibility(extent) ?? 0) : 0.0,
                      shown: 1 - (widget.layout?.fullProgress(extent) ?? 0)))),
            // The building sheet has a close button of its own.
            silentClose: !widget.buildingMockup,
            closeLabel: widget.closeLabel,
            onToggle: widget.layout == null ? widget.controller.toggle : () => widget.controller._request(widget.layout!.cycle(_target)),
            toggleLabel: widget.layout == null ? (widget.controller.detent == SteriaSheetDetent.full
                ? widget.collapseLabel : widget.expandLabel) : switch (_target) {
                  SteriaSheetDetent.compact => 'Короткое положение. ${widget.expandLabel}',
                  SteriaSheetDetent.medium => 'Среднее положение. ${widget.expandLabel}',
                  SteriaSheetDetent.full => 'Полное положение. ${widget.layout!.positions.length==2?widget.closeLabel:widget.collapseLabel}',
                  SteriaSheetDetent.closed => widget.expandLabel,
                },
            onCatch: _catch, onResume: _resume,
            onStart: _startDrag, onDelta: _moveDrag,
            onEnd: _endDrag, onCancel: _cancelDrag,
            child: widget.header == null ? null : ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.max(0, math.min(widget.maxHeight * .5 - 90, bounds.maxHeight * .4 - 28)),
              ),
              child: SingleChildScrollView(child: widget.header),
            ),
          );
          final body = SteriaSheetBodyDrag(
            expandOnUp: () => widget.layout != null && _target != SteriaSheetDetent.full,
            atTop: widget.atTopOverride ?? (() => !_scroll.hasClients || _scroll.offset <= .5),
            onCatch: _catch, onResume: _resume,
            onStart: _startDrag, onDelta: _moveDrag,
            onEnd: _endDrag, onCancel: _cancelDrag,
            child: widget.builder(context, _scroll),
          );
          if (_mock) return Stack(children: [
            // Medium/full title is noninteractive; the 44pt grip can cover
            // its upper blank area without overlapping a row/button.
            Positioned.fill(top: widget.buildingMockup ? 0 : widget.cityBodyTop, child: body),
            // The full building card covers the screen: its arrow leads back,
            // and an invisible grip over the photo would only catch taps.
            if (!buildingFull) Align(alignment: Alignment.topCenter, child: SizedBox(width: _gripWidth, child: header)),
          ]);
          return Column(children: [
            header,
            Expanded(child: body),
            if (widget.footer != null && bounds.maxHeight >= 120)
              ConstrainedBox(constraints: BoxConstraints(maxHeight: bounds.maxHeight * .3),
                child: SingleChildScrollView(child: widget.footer!)),
          ]);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _motion,
    // The facts, controls, source rows and their scroll controller are
    // retained during each drag frame. Only the panel's layout is changed.
    child: _panel(context),
    builder: (context, panel) {
      final extent = _motion.value.clamp(0.0, 1.0).toDouble();
      if (widget.maxHeight <= 0 ||
          extent <= .001 && widget.controller.detent == SteriaSheetDetent.closed) {
        return const SizedBox.shrink();
      }
      if (widget.layout case final layout?) {
        // Below the short position the finished capsule slides behind the
        // edge of the screen instead of being squeezed into a line.
        final short = layout.positions.contains(SteriaSheetDetent.compact)
            ? layout.fraction(SteriaSheetDetent.compact) : 0.0;
        final shape = math.max(extent, short);
        final sunk = (shape - extent) * layout.available;
        final height = layout.visibleHeight(shape);
        if (height <= 0) return const SizedBox.shrink();
        final bottom = layout.bottom(shape);
        final inset = layout.horizontalInset(extent);
        final safe = MediaQuery.paddingOf(context);
        final floating = layout.fullInset > 0;
        final full = layout.fullProgress(extent);
        final safeFraction = floating ? 1.0 : 1 - full;
        final compactness = _mock ? layout.tabVisibility(extent) : 0.0;
        // An invisible strip above the capsule widens the target of the
        // central grip, so that it never covers a chip.
        final materialTop = compactness * _gripSlop;
        final round = math.min((widget.panelColor == null ? 38.0 : 28.0) + compactness * 12, math.max(0.0, height - materialTop) / 2);
        final radius = BorderRadius.vertical(
          // The full building card has square corners at the edges of the
          // screen and gets round ones as soon as it is pulled away.
          top: Radius.circular(round * (widget.buildingMockup ? math.min(1.0, (1 - full) * 6) : 1)),
          bottom: Radius.circular(floating ? round : round * (1 - full)),
        );
        return Transform.translate(offset: Offset(0, sunk),
          child: Align(alignment: Alignment.bottomCenter, child: Padding(
          padding: EdgeInsets.fromLTRB(
            inset + safe.left * safeFraction, 0,
            inset + safe.right * safeFraction, bottom),
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640),
            child: SizedBox(height: height, width: double.infinity,
              child: ClipRect(clipper: const _SheetShadowClipper(), child: OverflowBox(alignment: Alignment.topCenter,
                minHeight: math.max(height, layout.compactHeight),
                maxHeight: math.max(height, layout.compactHeight),
                child: _mock ? Stack(fit: StackFit.expand, children: [
                  Positioned.fill(top: materialTop, child: _AdaptiveSheetMaterial(
                    radius: radius, progress: widget.panelColor == null ? full : 1,
                    compactness: compactness, cityMockup: true,
                    page: widget.buildingMockup ? BuildingSheetMetrics.page(context) : widget.panelColor,
                    child: const SizedBox.expand())),
                  ClipPath(clipper: _CitySheetClipper(radius, materialTop, _gripWidth), child: panel!),
                ]) : _AdaptiveSheetMaterial(radius: radius, progress: full, child: panel!),
              )),
            ),
          ),
        )));
      }
      final height = extent * widget.maxHeight;
      final layoutHeight = math.max(widget.maxHeight * .5, height);
      final overflow = math.max(0.0, _motion.value - 1) * widget.maxHeight;
      return Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.only(bottom: widget.bottomInset),
          child: ClipRect(
            child: SizedBox(
              height: height,
              width: double.infinity,
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minHeight: layoutHeight,
                maxHeight: layoutHeight,
                child: Transform.translate(
                  offset: Offset(0, -overflow),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: glassContentWidth),
                      child: panel!,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

}

class _SheetFocus extends StatefulWidget {
  const _SheetFocus({required this.onClose, required this.child, this.detent, this.autoFocus = true});
  final bool autoFocus;
  final VoidCallback onClose;
  final Widget child;

  /// A new position may take the focused control away. The sheet then keeps
  /// the focus itself, or Escape would stop working after the full screen.
  final SteriaSheetDetent? detent;

  @override
  State<_SheetFocus> createState() => _SheetFocusState();
}

class _SheetFocusState extends State<_SheetFocus> {
  final _node = FocusNode(skipTraversal: true, debugLabel: 'sheet');

  @override
  void didUpdateWidget(_SheetFocus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.autoFocus || oldWidget.detent == widget.detent || !_node.hasFocus) return;
    // The focus manager moves the focus in a microtask after the build.
    WidgetsBinding.instance.addPostFrameCallback((_) => Timer.run(() {
      if (mounted && widget.autoFocus && !_node.hasFocus && widget.detent != SteriaSheetDetent.closed) _node.requestFocus();
    }));
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: widget.autoFocus,
    focusNode: _node,
    onKeyEvent: (_, event) {
      if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
        widget.onClose();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: widget.child,
  );
}

class _SheetSurface extends StatelessWidget {
  const _SheetSurface({required this.child, this.transparent = false});
  final Widget child;
  final bool transparent;

  @override
  Widget build(BuildContext context) {
    if (transparent) return Material(type: MaterialType.transparency, child: child);
    final glass = Theme.of(context).extension<GlassColors>();
    return glass != null
        ? GlassSurface(radius: 28, blur: false, shadow: false, minTint: .96, child: child)
        : Material(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            clipBehavior: Clip.antiAlias,
            child: child,
          );
  }
}

/// Height of the invisible part of the grip above the short city sheet.
const steriaCapsuleGripSlop = 16.0;
/// The same over the short building sheet.
const buildingCapsuleGripSlop = 12.0;

/// Where the content of the city sheet starts, in every position. The last
/// points of the 44pt grip lie over its empty top.
const citySheetBodyTop = 26.0;

/// Leaves room for the shadow around the sheet.
class _SheetShadowClipper extends CustomClipper<Rect> {
  const _SheetShadowClipper();
  @override
  Rect getClip(Size size) => (Offset.zero & size).inflate(40);
  @override
  bool shouldReclip(_SheetShadowClipper oldClipper) => false;
}

/// The light rim and the soft shadow of the glass. Both fade out as the sheet
/// becomes an opaque page at the edges of the screen.
class _SheetEdgePainter extends CustomPainter {
  const _SheetEdgePainter(this.radius, this.colors, this.strength);
  final BorderRadius radius;
  final GlassColors colors;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    if (strength <= 0 || size.isEmpty) return;
    final shape = radius.toRRect(Offset.zero & size);
    Color faded(Color color) => color.withValues(alpha: color.a * strength);
    canvas
      ..save()
      ..clipPath(Path()
        ..fillType = PathFillType.evenOdd
        ..addRect((Offset.zero & size).inflate(40))
        ..addRRect(shape))
      ..drawRRect(shape.shift(const Offset(0, 4)), Paint()
        ..color = faded(colors.shadow)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10))
      ..restore()
      ..drawRRect(shape.inflate(.25), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .75
        ..color = faded(colors.edge))
      ..drawRRect(shape.deflate(.75), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [for (final part in const [1.0, .2, .2, .7]) faded(colors.highlight.withValues(alpha: colors.highlight.a * part))],
          stops: const [0, .35, .7, 1]).createShader(Offset.zero & size));
  }

  @override
  bool shouldRepaint(_SheetEdgePainter old) =>
      old.radius != radius || old.colors != colors || old.strength != strength;
}

/// Paint and hit-test the content inside the real rounded capsule while
/// retaining only the central handle's invisible extension above the glass.
/// This prevents the scrolling list bleeding through rounded bottom corners.
class _CitySheetClipper extends CustomClipper<Path> {
  const _CitySheetClipper(this.radius, this.top, this.gripWidth);
  final BorderRadius radius;
  final double top, gripWidth;
  @override
  Path getClip(Size size) => Path()
    ..addRRect(radius.toRRect(Rect.fromLTRB(0, top, size.width, size.height)))
    ..addRect(Rect.fromCenter(center: Offset(size.width/2, 22),
      width: math.min(gripWidth, size.width), height: 44));
  @override
  bool shouldReclip(covariant _CitySheetClipper oldClipper) =>
      radius != oldClipper.radius || top != oldClipper.top || gripWidth != oldClipper.gripWidth;
}

class _AdaptiveSheetMaterial extends StatelessWidget {
  const _AdaptiveSheetMaterial({required this.radius, required this.progress, required this.child,
    this.compactness = 0, this.cityMockup = false, this.page});
  final BorderRadius radius;
  final double progress, compactness;
  final bool cityMockup;
  /// Colour of the full position, if it is not the usual background.
  final Color? page;
  final Widget child;
  /// The same glass as the bars: diffused and with livelier colours.
  static final _cityGlass = glassFilter(14);
  static final _sheetGlass = ImageFilter.blur(sigmaX: 8, sigmaY: 8);
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = theme.extension<GlassColors>();
    final solid = page ?? (cityMockup ? glass?.background ?? theme.colorScheme.surface : theme.colorScheme.surface);
    if (glass == null) return ClipRRect(borderRadius: radius,
      child: ColoredBox(color: solid, child: child));
    final preference = context.select((AppearanceCubit c)=>c.state.glassTint);
    final highContrast = MediaQuery.highContrastOf(context);
    // Thin enough to see the map, dense enough for 4.5:1 text on any of it.
    final thin = theme.brightness == Brightness.dark ? .78 : .72;
    final tint = highContrast ? 1.0 : math.max(cityMockup ? thin - compactness*.04 : .78, preference);
    final base = glass.glass.withValues(alpha: tint);
    final color = Color.lerp(base, solid, progress)!;
    // Keep the gesture recognizers and focused fields mounted when the
    // first drag frame leaves the full position and enables the blur.
    final surface = ClipRRect(
      borderRadius: radius,
      child: Stack(fit: StackFit.passthrough, children: [
        if (!highContrast && progress < 1 && tint < 1)
          Positioned.fill(child: BackdropFilter(
            filter: cityMockup ? _cityGlass : _sheetGlass,
            child: const SizedBox.expand(),
          )),
        ColoredBox(color: color, child: child),
      ]),
    );
    return cityMockup ? CustomPaint(
      foregroundPainter: _SheetEdgePainter(radius, glass, 1 - progress), child: surface) : surface;
  }
}

/// Shared direct handle gesture for ordinary, map and root overlay sheets.
/// A raw down can catch settling motion; the vertical recognizer owns only
/// its drag, not tap actions on the embedded handle control.
class SteriaSheetHandleDrag extends StatefulWidget {
  const SteriaSheetHandleDrag({
    super.key, required this.child,
    required this.onCatch, required this.onResume,
    required this.onStart, required this.onDelta,
    required this.onEnd, required this.onCancel,
  });
  final Widget child;
  final VoidCallback onResume, onStart, onCancel;
  final bool Function() onCatch;
  final ValueChanged<double> onDelta, onEnd;

  @override
  State<SteriaSheetHandleDrag> createState() => _SteriaSheetHandleDragState();
}

class _SteriaSheetHandleDragState extends State<SteriaSheetHandleDrag> {
  int? _pointer;
  bool _caught = false, _drag = false;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      if (_pointer == null && event.buttons == kPrimaryButton) {
        _pointer = event.pointer;
        _caught = widget.onCatch();
      }
    },
    onPointerUp: (event) {
      if (_pointer != event.pointer) return;
      _pointer = null;
      if (_caught && !_drag) widget.onResume();
      _caught = false;
    },
    onPointerCancel: (event) {
      if (_pointer != event.pointer) return;
      _pointer = null;
      if (_drag) {
        _drag = false;
        widget.onCancel();
      } else if (_caught) {
        widget.onResume();
      }
      _caught = false;
    },
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      dragStartBehavior: DragStartBehavior.down,
      onVerticalDragStart: (_) {
        _drag = true;
        widget.onStart();
      },
      onVerticalDragUpdate: (event) => widget.onDelta(event.delta.dy),
      onVerticalDragEnd: (event) {
        _drag = false;
        widget.onEnd(event.primaryVelocity ?? 0);
      },
      onVerticalDragCancel: () {
        final active = _drag;
        _drag = false;
        if (active) widget.onCancel();
      },
      child: widget.child,
    ),
  );
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({
    required this.onClose, required this.closeLabel,
    required this.onCatch, required this.onResume,
    required this.onStart, required this.onDelta, required this.onEnd,
    required this.onCancel, this.onToggle, this.toggleLabel, this.child, this.handleHeight = 46,
    this.barAlignment = const AlwaysStoppedAnimation(Alignment.center), this.barOverPicture,
    this.silentClose = true,
  });
  final VoidCallback onClose, onResume, onStart, onCancel;
  final bool Function() onCatch;
  final ValueChanged<double> onDelta, onEnd;
  final String closeLabel;
  final double handleHeight;
  final Animation<AlignmentGeometry> barAlignment;
  /// How far the bar lies over the picture of a building, and how visible it is.
  final Animation<({double picture, double shown})>? barOverPicture;
  /// Whether the header offers closing to screen readers itself.
  final bool silentClose;
  final VoidCallback? onToggle;
  final String? toggleLabel;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    final bar = (colors?.secondaryLabel ?? Theme.of(context).colorScheme.onSurfaceVariant);
    Widget grip(double picture, double shown) => Container(
      key: const ValueKey('steria-sheet-grip-visual'), width: 36, height: 5,
      decoration: BoxDecoration(
        color: Color.lerp(bar.withValues(alpha: .55), Colors.white, picture)!.withValues(
          alpha: (.55 + .45 * picture) * shown),
        borderRadius: BorderRadius.circular(3),
        boxShadow: picture * shown > 0
            ? [BoxShadow(color: Colors.black.withValues(alpha: .4 * picture * shown), blurRadius: 2)] : null),
    );
    final handle = AlignTransition(alignment: barAlignment, child: barOverPicture == null
        ? grip(0, 1)
        : ValueListenableBuilder(valueListenable: barOverPicture!,
            builder: (_, value, _) => grip(value.picture, value.shown)));
    return SteriaSheetHandleDrag(
      onCatch: onCatch, onResume: onResume,
      onStart: onStart, onDelta: onDelta,
      onEnd: onEnd, onCancel: onCancel,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              // The owner asked for no cross in sheets (AGENTS.md, «No cross
              // in sheets»). The handle is the visible control; closing stays
              // available to the keyboard (Escape) and screen readers.
              child: onToggle == null
                  ? SteriaPressable(
                      key: const ValueKey('steria-sheet-handle'),
                      label: closeLabel,
                      onTap: onClose,
                      scale: 1,
                      child: SizedBox(height: handleHeight, width: double.infinity, child: handle),
                    )
                  : Row(
                      children: [
                        if (silentClose) SizedBox(width: handleHeight),
                        Expanded(
                          child: SteriaPressable(
                            key: const ValueKey('steria-sheet-detent'),
                            label: toggleLabel,
                            onTap: onToggle,
                            child: SizedBox(height: handleHeight, child: handle),
                          ),
                        ),
                        // Draws nothing: a tap on this handle changes the
                        // height, so screen readers need a separate action.
                        if (silentClose) Semantics(
                          key: const ValueKey('steria-sheet-close-semantics'),
                          container: true,
                          button: true,
                          label: closeLabel,
                          onTap: onClose,
                          child: SizedBox.square(dimension: handleHeight),
                        ),
                      ],
                    ),
            ),
            if (child case final header?) header,
          ],
        ),
    );
  }
}

/// The nested list keeps its native swipe/scroll recognizer. When a downward
/// drag reaches its top boundary, a raw pointer observer takes over sheet
/// movement only, without creating an extra tap or scrolling the list below
/// zero. The child is explicitly clamped, including iOS overscroll.
class SteriaSheetBodyDrag extends StatefulWidget {
  const SteriaSheetBodyDrag({
    required this.child, required this.onCatch, required this.onResume,
    required this.onStart, required this.onDelta, required this.onEnd,
    required this.onCancel, this.atTop, this.canStart, this.enabled,
    this.lockScrollPhysics = true, this.expandOnUp,
  });
  final Widget child;
  final bool Function()? atTop;
  /// Optional protected region (for example a live onboarding demonstration).
  final bool Function(Offset globalPosition)? canStart;
  final bool Function()? enabled;
  final bool Function()? expandOnUp;
  /// Interactive root overlays may keep the native scroll recognizer
  /// attached and hold its controller at zero rather than replace physics
  /// mid-pointer. Other sheets lock the nested physics during the drag.
  final bool lockScrollPhysics;
  final bool Function() onCatch;
  final VoidCallback onResume, onStart, onCancel;
  final ValueChanged<double> onDelta, onEnd;

  @override
  State<SteriaSheetBodyDrag> createState() => SteriaSheetBodyDragState();
}

class SteriaSheetBodyDragState extends State<SteriaSheetBodyDrag> {
  int? _pointer;
  Offset? _origin;
  VelocityTracker? _velocity;
  bool _dragging = false, _caught = false, _top = true, _horizontal = false;

  bool get _isTop => widget.atTop?.call() ?? _top;

  void _metrics(ScrollMetrics metrics) {
    if (metrics.axis == Axis.vertical) _top = metrics.extentBefore <= .5;
  }

  void _down(PointerDownEvent event) {
    if (_pointer != null || event.buttons != kPrimaryButton ||
        widget.canStart?.call(event.position) == false ||
        widget.enabled?.call() == false) return;
    _pointer = event.pointer;
    _origin = event.position;
    _velocity = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
    _horizontal = false;
    _caught = widget.onCatch();
  }

  void _move(PointerMoveEvent event) {
    if (_pointer != event.pointer || _origin == null) return;
    _velocity?.addPosition(event.timeStamp, event.position);
    final delta = event.position - _origin!;
    if (!_dragging) {
      if (delta.dx.abs() > kTouchSlop && delta.dx.abs() > delta.dy.abs()) {
        _horizontal = true;
      }
      final upward = delta.dy < -kTouchSlop && event.delta.dy < 0 && widget.expandOnUp?.call() == true;
      final downward = _isTop && delta.dy > kTouchSlop && event.delta.dy > 0;
      if (_horizontal || widget.enabled?.call() == false || (!upward && !downward) ||
          delta.dy.abs() <= delta.dx.abs()) return;
      if (widget.lockScrollPhysics) {
        setState(() => _dragging = true);
      } else {
        _dragging = true;
      }
      widget.onStart();
    }
    widget.onDelta(event.delta.dy);
  }

  void _end(PointerEvent event, {required bool cancelled}) {
    if (_pointer != event.pointer) return;
    final velocity = _velocity?.getVelocity().pixelsPerSecond.dy ?? 0;
    if (_dragging) {
      if (cancelled) widget.onCancel();
      else widget.onEnd(velocity);
    } else if (_caught) {
      widget.onResume();
    }
    _pointer = null;
    _origin = null;
    _velocity = null;
    if (_dragging) {
      if (widget.lockScrollPhysics) {
        setState(() => _dragging = false);
      } else {
        _dragging = false;
      }
    }
    _caught = false;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: _down, onPointerMove: _move,
    onPointerUp: (event) => _end(event, cancelled: false),
    onPointerCancel: (event) => _end(event, cancelled: true),
    child: NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) _metrics(notification.metrics);
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth == 0) _metrics(notification.metrics);
          return false;
        },
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(
            physics: _dragging && widget.lockScrollPhysics
                ? const NeverScrollableScrollPhysics()
                : const ClampingScrollPhysics(),
          ),
          child: widget.child,
        ),
      ),
    ),
  );
}

/// One-height ordinary action/evidence sheet. Use the navigator's native
/// modal barrier and route result, but one shared surface and gesture policy
/// for both designs. Dragging drives the route's actual transition rather
/// than moving a second nested copy of the sheet.
Future<T?> showSteriaModalSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final navigator = Navigator.of(context);
  return navigator.push<T>(_SteriaModalRoute<T>(
    builder: builder,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    dismissLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    reduced: SteriaMotion.reduced(context),
  ));
}

/// PopupRoute retains the native barrier, typed Navigator result, Back and
/// route-completion semantics. A *linear* position transform is essential:
/// evaluating a curved route progress while dragging would make the panel
/// move a different number of pixels than the pointer. No second offset or
/// competing BottomSheet drag recognizer is involved.
class _SteriaModalRoute<T> extends PopupRoute<T> {
  _SteriaModalRoute({
    required this.builder, required this.themes,
    required this.dismissLabel, required this.reduced,
  });

  final WidgetBuilder builder;
  final CapturedThemes themes;
  final String dismissLabel;
  final bool reduced;
  late final AnimationController _motion;

  @override
  Duration get transitionDuration => reduced ? Duration.zero : SteriaMotion.transition;
  @override
  Duration get reverseTransitionDuration => reduced ? Duration.zero : SteriaMotion.pressOut;
  @override
  bool get barrierDismissible => true;
  @override
  Color get barrierColor => Colors.black54;
  @override
  String get barrierLabel => dismissLabel;

  @override
  AnimationController createAnimationController() {
    _motion = super.createAnimationController();
    return _motion;
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => themes.wrap(
    SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: SlideTransition(
            position: animation.drive(Tween(
              begin: const Offset(0, 1), end: Offset.zero,
            )),
            // Native BottomSheet material shell and route semantics, but
            // gestures belong to the shared frame only. Parent is a modal
            // route, unlike SteriaSheetHost's panel-only surface.
            child: BottomSheet(
              enableDrag: false,
              showDragHandle: false,
              backgroundColor: Colors.transparent,
              elevation: 0,
              onClosing: () {
                if (isCurrent) navigator?.pop<T>();
              },
              builder: (_) => _ModalSheetFrame<T>(motion: _motion, builder: builder),
            ),
          ),
        ),
      ),
    ),
  );
}

class _ModalSheetFrame<T> extends StatefulWidget {
  const _ModalSheetFrame({required this.motion, required this.builder});
  final AnimationController motion;
  final WidgetBuilder builder;

  @override
  State<_ModalSheetFrame<T>> createState() => _ModalSheetFrameState<T>();
}

class _ModalSheetFrameState<T> extends State<_ModalSheetFrame<T>> {
  final _surface = GlobalKey();
  double _raw = 1, _overflow = 0;
  bool _drag = false, _closing = false;
  Timer? _limit;
  int _settleRevision = 0;

  double get _height => _surface.currentContext?.size?.height ?? 1;
  AnimationController get _motion => widget.motion;

  void _stop() {
    _limit?.cancel();
    _settleRevision++;
    _motion.stop();
  }

  bool _catch() {
    if (!_motion.isAnimating || _closing) return false;
    _stop();
    return true;
  }

  void _resume() {
    if (!_drag && !_closing) _settle(open: true);
  }

  void _start() {
    if (_closing) return;
    _stop();
    _raw = _motion.value;
    _drag = true;
  }

  void _delta(double pixels) {
    if (!_drag || _closing || _height <= 0) return;
    _raw -= pixels / _height;
    final resisted = SteriaMotion.rubberBand(_raw, 1);
    _motion.value = resisted.clamp(0.0, 1.0).toDouble();
    final overflow = math.max(0.0, resisted - 1) * _height;
    if (_overflow != overflow) setState(() => _overflow = overflow);
  }

  void _close() {
    if (_closing || ModalRoute.of(context)?.isCurrent != true) return;
    _closing = true;
    _limit?.cancel();
    _settleRevision++;
    // Explicit close/back keeps native result and reverse route motion.
    Navigator.of(context).pop<T>();
  }

  void _end(double velocity) {
    if (!_drag || _closing) return;
    _drag = false;
    final fractionVelocity = _height <= 0 ? 0.0 : -velocity / _height;
    final destination = steriaModalDestinationForPixels(
      (1 - _motion.value) * _height, velocity, _height,
    );
    _settle(
      open: destination == SteriaSheetDetent.full,
      velocity: fractionVelocity,
      fling: fractionVelocity.abs() > .1,
    );
  }

  void _cancel() {
    if (!_drag) return;
    _drag = false;
    _settle(open: true);
  }

  void _settle({required bool open, double velocity = 0, bool fling = false}) {
    if (_closing || !mounted || ModalRoute.of(context)?.isCurrent != true) return;
    _stop();
    final revision = _settleRevision;
    if (_overflow != 0) setState(() => _overflow = 0);
    final target = open ? 1.0 : 0.0;
    void finish() {
      if (!mounted || _drag || _closing || revision != _settleRevision ||
          ModalRoute.of(context)?.isCurrent != true) return;
      _limit?.cancel();
      _motion.value = target;
      if (!open) _close();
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glass = Theme.of(context).extension<GlassColors>() != null;
    return SafeArea(
      key: _surface,
      top: false,
      minimum: EdgeInsets.all(glass ? 10 : 0),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: glassContentWidth),
        child: Transform.translate(
          offset: Offset(0, -_overflow),
          child: _SheetFocus(
            onClose: _close,
            child: _SheetSurface(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _SheetHeader(
                    onClose: _close, closeLabel: 'Закрыть',
                    onCatch: _catch, onResume: _resume,
                    onStart: _start, onDelta: _delta,
                    onEnd: _end, onCancel: _cancel,
                  ),
                  Flexible(
                    child: SteriaSheetBodyDrag(
                      onCatch: _catch, onResume: _resume,
                      onStart: _start, onDelta: _delta,
                      onEnd: _end, onCancel: _cancel,
                      child: widget.builder(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
