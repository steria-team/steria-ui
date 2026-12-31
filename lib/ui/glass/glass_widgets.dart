import 'dart:ui' as ui show Image, PictureRecorder;
import 'dart:ui' show lerpDouble;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'glass_surface.dart';
import 'glass_theme.dart';

/// Widest a column of content gets on tablets and desktops.
const double glassContentWidth = 640;

/// Soft colour spots that give the glass something to bend.
/// They drift when [shift] (the tab index) changes and stand still otherwise.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, this.shift = 0, required this.child});

  final double shift;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: shift),
      duration: GlassMotion.of(context, 900),
      curve: GlassMotion.curve,
      builder: (context, value, child) => CustomPaint(
        painter: _BlobPainter(
          colors.background,
          colors.blobs,
          value,
          resting: value == shift,
        ),
        child: child,
      ),
      child: RepaintBoundary(child: child),
    );
  }
}

class _BlobPainter extends CustomPainter {
  const _BlobPainter(
    this.background,
    this.blobs,
    this.shift, {
    required this.resting,
  });

  final Color background;
  final List<Color> blobs;
  final double shift;

  /// Whether the spots stand still, so that one picture serves many frames.
  final bool resting;

  /// The spots are smooth, so a small picture looks the same when stretched.
  static const _scale = 0.25;
  static (Color, List<Color>, double, Size)? _bakedKey;
  static ui.Image? _baked;

  @override
  void paint(Canvas canvas, Size size) {
    if (!resting || size.isEmpty) {
      _paintSpots(canvas, size);
      return;
    }
    final width = (size.width * _scale).ceil();
    final height = (size.height * _scale).ceil();
    final key = (background, blobs, shift, size);
    if (_bakedKey != key) {
      final recorder = ui.PictureRecorder();
      final small = Canvas(recorder)
        ..scale(width / size.width, height / size.height);
      _paintSpots(small, size);
      final picture = recorder.endRecording();
      _baked?.dispose();
      _baked = picture.toImageSync(width, height);
      _bakedKey = key;
      picture.dispose();
    }
    canvas.drawImageRect(
      _baked!,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  void _paintSpots(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    final centers = [
      Offset(0.1 + 0.3 * shift, 0.12 + 0.08 * shift),
      Offset(1.0 - 0.35 * shift, 0.42 + 0.12 * shift),
      Offset(0.15 + 0.35 * shift, 0.95 - 0.1 * shift),
    ];
    final radius = size.longestSide * 0.42;
    for (var i = 0; i < centers.length; i++) {
      final center = centers[i].scale(size.width, size.height);
      final circle = Rect.fromCircle(center: center, radius: radius);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              blobs[i].withValues(alpha: 0.75),
              blobs[i].withValues(alpha: 0),
            ],
          ).createShader(circle),
      );
    }
  }

  @override
  bool shouldRepaint(_BlobPainter old) =>
      old.shift != shift ||
      old.background != background ||
      old.blobs != blobs ||
      old.resting != resting;
}

/// Shrinks slightly under the finger, like iOS controls do.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onTap,
    required this.child,
    this.label,
    this.scale = 0.97,
  });

  final VoidCallback onTap;
  final Widget child;
  final String? label;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool down) => setState(() => _down = down);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _set(true),
          onTapUp: (_) => _set(false),
          onTapCancel: () => _set(false),
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _down && !MediaQuery.disableAnimationsOf(context)
                ? widget.scale
                : 1,
            duration: GlassMotion.of(context, _down ? 100 : 220),
            curve: _down ? Curves.easeOut : GlassMotion.curve,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Fades and lifts [child] into place once; a higher [order] starts later.
/// In a list it stays alive, so scrolling back does not play it again.
class Appear extends StatefulWidget {
  const Appear({super.key, this.order = 0, required this.child});

  final int order;
  final Widget child;

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    final order = widget.order;
    final total = 300 + 60 * order;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: GlassMotion.of(context, total),
      curve: Interval(60 * order / total, 1, curve: GlassMotion.curve),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - t)),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

/// A scrolling page with a large title that shrinks into a blurred top bar.
class GlassPage extends StatefulWidget {
  const GlassPage({
    super.key,
    required this.title,
    required this.children,
    this.bottomSpace = 0,
    this.onBack,
    this.contentSlivers,
  });

  final String title;
  final List<Widget> children;

  /// Optional lazy collection after the ordinary bounded page header.
  final List<Widget>? contentSlivers;

  /// Height of what floats above the tab bar.
  final double bottomSpace;

  /// Set for a page over the tabs: it has a back button and no tab bar.
  final VoidCallback? onBack;

  @override
  State<GlassPage> createState() => _GlassPageState();
}

class _GlassPageState extends State<GlassPage> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    final insets = MediaQuery.paddingOf(context);
    return Stack(
      children: [
        if (widget.contentSlivers == null)
        ListView(
          controller: _scroll,
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            16 + insets.left,
            insets.top + (widget.onBack == null ? 28 : 78),
            16 + insets.right,
            // Room for the floating tab bar, or for the keyboard.
            insets.bottom +
                (widget.onBack == null ? 110 : 32) +
                widget.bottomSpace +
                MediaQuery.viewInsetsOf(context).bottom,
          ),
          // Separate items, so that a long page only builds what is in sight.
          children: [
            for (final child in [
              Semantics(
                header: true,
                child: Text(
                  widget.title,
                  style: TextStyle(
                    color: colors.label,
                    fontSize: 34,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              ...widget.children,
            ])
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: glassContentWidth,
                  ),
                  child: SizedBox(width: double.infinity, child: child),
                ),
              ),
          ],
        )
        else
        CustomScrollView(
          controller: _scroll,
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16 + insets.left,
                insets.top + (widget.onBack == null ? 28 : 78),
                16 + insets.right,
                0,
              ),
              sliver: SliverMainAxisGroup(slivers: [
                SliverList.list(children: [
                  for (final child in [
                    Semantics(
                      header: true,
                      child: Text(
                        widget.title,
                        style: TextStyle(
                          color: colors.label,
                          fontSize: 34,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ...widget.children,
                  ])
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: glassContentWidth),
                        child: SizedBox(width: double.infinity, child: child),
                      ),
                    ),
                ]),
                ...?widget.contentSlivers,
              ]),
            ),
            SliverToBoxAdapter(child: SizedBox(
              height: insets.bottom + (widget.onBack == null ? 110 : 32) +
                  widget.bottomSpace + MediaQuery.viewInsetsOf(context).bottom,
            )),
          ],
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: AnimatedBuilder(
            animation: _scroll,
            builder: (context, _) {
              final offset = _scroll.hasClients ? _scroll.offset : 0.0;
              final t = ((offset - 16) / 36).clamp(0.0, 1.0);
              if (t == 0) return const SizedBox.shrink();
              return _TopBar(
                title: widget.title,
                t: t,
                top: insets.top,
                height: widget.onBack == null ? 44 : 62,
              );
            },
          ),
        ),
        if (widget.onBack case final onBack?)
          Positioned(
            top: insets.top + 8,
            left: insets.left + 16,
            child: GlassIconButton(
              icon: CupertinoIcons.chevron_back,
              label: 'Назад',
              onTap: onBack,
            ),
          ),
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.t,
    required this.top,
    required this.height,
  });

  final String title;
  final double t;
  final double top;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: ClipRect(
          child: BackdropFilter(
            filter: glassFilter(0.1 + 18 * t),
            child: Container(
              height: top + height,
              // Clear of the back button.
              padding: EdgeInsets.fromLTRB(70, top, 70, 0),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.background.withValues(alpha: 0.72 * t),
                border: Border(
                  bottom: BorderSide(
                    color: colors.separator.withValues(
                      alpha: colors.separator.a * t,
                    ),
                    width: 0.5,
                  ),
                ),
              ),
              child: Transform.translate(
                offset: Offset(0, 8 * (1 - t)),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.label.withValues(alpha: t),
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Round glass button that floats over content.
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      label: label,
      scale: 0.9,
      child: GlassSurface(
        radius: 23,
        minTint: 0.35,
        child: SizedBox.square(
          dimension: 46,
          child: Icon(icon, size: 22, color: GlassColors.of(context).label),
        ),
      ),
    );
  }
}

/// Segmented control whose selection slides between the options.
class GlassSegments<T> extends StatelessWidget {
  const GlassSegments({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    final keys = options.keys.toList();
    final x = lerpDouble(-1, 1, keys.indexOf(value) / (keys.length - 1))!;
    return Container(
      height: 44,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.fill,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            alignment: Alignment(x, 0),
            duration: GlassMotion.of(context, 260),
            curve: GlassMotion.curve,
            child: FractionallySizedBox(
              widthFactor: 1 / keys.length,
              heightFactor: 1,
              child: const GlassSurface(
                radius: 19,
                blur: false,
                shadow: false,
                minTint: 0.6,
                child: SizedBox.expand(),
              ),
            ),
          ),
          Row(
            children: [
              for (final MapEntry(:key, value: text) in options.entries)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: key == value,
                    child: Pressable(
                      scale: .98,
                      onTap: () => onChanged(key),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            text,
                            style: TextStyle(
                              color: colors.label,
                              fontSize: 15,
                              fontWeight: key == value
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
