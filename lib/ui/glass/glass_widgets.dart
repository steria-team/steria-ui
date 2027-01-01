import 'dart:async';
import 'dart:ui' as ui show Image, PictureRecorder;
import 'dart:ui' show lerpDouble;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/widgets/tab_reselect_scroll.dart';

import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'package:steriaf/ui/widgets/steria_motion.dart';

import 'glass_surface.dart';
import 'glass_theme.dart';

/// Widest a column of content gets on tablets and desktops.
const double glassContentWidth = 640;

/// Stationary soft colour spots behind the glass. Only theme/size changes
/// invalidate the baked backdrop; tab navigation moves the content and pill,
/// not decorative full-screen gradients.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return Stack(fit: StackFit.expand, children: [
      RepaintBoundary(
        key: const ValueKey('glass-static-backdrop'),
        child: CustomPaint(painter: _BlobPainter(colors.background, colors.blobs)),
      ),
      RepaintBoundary(child: child),
    ]);
  }
}

class _BlobPainter extends CustomPainter {
  const _BlobPainter(this.background, this.blobs);

  final Color background;
  final List<Color> blobs;
  /// The spots are smooth, so a small picture looks the same when stretched.
  static const _scale = 0.25;
  static (Color, List<Color>, Size)? _bakedKey;
  static ui.Image? _baked;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final width = (size.width * _scale).ceil();
    final height = (size.height * _scale).ceil();
    final key = (background, blobs, size);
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
      const Offset(0.1, 0.12),
      const Offset(1.0, 0.42),
      const Offset(0.15, 0.95),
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
      old.background != background || old.blobs != blobs;
}

/// Common Glass response; individual control actions still follow a tap.
class Pressable extends StatelessWidget {
  const Pressable({super.key, required this.onTap, required this.child,
    this.label, this.scale = .97, this.highlight = false, this.disabledReason,
    this.minimumTarget = true});
  final VoidCallback? onTap;
  final Widget child;
  final String? label, disabledReason;
  final double scale;
  final bool highlight, minimumTarget;
  @override
  Widget build(BuildContext context) => SteriaPressable(
    onTap: onTap, label: label, scale: scale, highlight: highlight,
    disabledReason: disabledReason, minimumTarget: minimumTarget, child: child,
  );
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
    final delay = widget.order.clamp(0, 3).toInt() * 24;
    final total = 240 + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: GlassMotion.of(context, total),
      curve: Interval(delay / total, 1, curve: GlassMotion.curve),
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
    this.tabDestination,
    this.titlePrefix,
    this.backLabel,
  });

  final String title;
  final List<Widget> children;

  /// Optional lazy collection after the ordinary bounded page header.
  final List<Widget>? contentSlivers;
  final int? tabDestination;
  final Widget? titlePrefix;
  final String? backLabel;

  /// Height of what floats above the tab bar.
  final double bottomSpace;

  /// Set for a page over the tabs: it has a back button and no tab bar.
  final VoidCallback? onBack;

  @override
  State<GlassPage> createState() => _GlassPageState();
}

class _GlassPageState extends State<GlassPage> {
  final _headerProgress = ValueNotifier<double>(0);
  late final _scroll = ScrollController(onAttach: (_) {
    // A restored PageStorage offset is available after the first layout.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateHeaderProgress();
    });
  });
  StreamSubscription<int>? _reselect;

  void _updateHeaderProgress() {
    if (!_scroll.hasClients) return;
    // ValueNotifier suppresses identical values: at either plateau, scrolling
    // need not rebuild the identical header or allocate a new blur filter.
    _headerProgress.value = ((_scroll.offset - 16) / 36).clamp(0.0, 1.0).toDouble();
  }
  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateHeaderProgress);
    if (widget.tabDestination != null) {
      _reselect = context.read<NavigatorBloc>().reselected.listen((target) {
        if (mounted && widget.tabDestination == target) scrollTabToTop(context, _scroll);
      });
    }
  }
  @override
  void dispose() {
    _reselect?.cancel();
    _scroll.removeListener(_updateHeaderProgress);
    _scroll.dispose();
    _headerProgress.dispose();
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
            insets.top + (widget.onBack != null ? 78 : widget.titlePrefix != null ? 20 : 28),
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
              if (widget.titlePrefix case final prefix?) ...[
                prefix,
                const SizedBox(height: 18),
              ],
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
                insets.top + (widget.onBack != null ? 78 : widget.titlePrefix != null ? 20 : 28),
                16 + insets.right,
                0,
              ),
              sliver: SliverMainAxisGroup(slivers: [
                SliverList.list(children: [
                  for (final child in [
                    if (widget.titlePrefix case final prefix?) ...[
                      prefix,
                      const SizedBox(height: 18),
                    ],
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
          child: ValueListenableBuilder<double>(
            valueListenable: _headerProgress,
            builder: (context, t, _) {
              if (t == 0) return const SizedBox.shrink();
              return _TopBar(
                key: const ValueKey('glass-page-sticky-header'),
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
            child: ValueListenableBuilder<double>(
              valueListenable: _headerProgress,
              builder: (context, progress, _) =>
                  // The compact header reserves room for an icon. Collapse the
                  // descriptive back label as soon as that header appears.
                  widget.backLabel != null && progress == 0
                      ? TextButton.icon(
                          onPressed: onBack,
                          icon: const Icon(CupertinoIcons.chevron_back, size: 20),
                          label: Text(widget.backLabel!),
                        )
                      : GlassIconButton(
                          icon: CupertinoIcons.chevron_back,
                          label: 'Назад',
                          onTap: onBack,
                        ),
            ),
          ),
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    super.key,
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
    final x = keys.length <= 1 ? 0.0 : lerpDouble(-1, 1, keys.indexOf(value) / (keys.length - 1))!;
    return Container(
      height: 50,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.fill,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            alignment: Alignment(x, 0),
            duration: SteriaMotion.movement(context),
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
