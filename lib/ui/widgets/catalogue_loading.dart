import 'steria_motion.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/discovery_metadata.dart';

/// A quick read gets no flashing indicator. A slow read paints one static
/// placeholder after 200 ms, with no animation/ticker and no network effect.
class DelayedStaticLoading extends StatefulWidget {
  const DelayedStaticLoading({
    super.key,
    required this.child,
    this.reserveSpace = false,
  });

  final Widget child;
  final bool reserveSpace;
  static const delay = SteriaMotion.loadingDelay;

  @override
  State<DelayedStaticLoading> createState() => _DelayedStaticLoadingState();
}

class _DelayedStaticLoadingState extends State<DelayedStaticLoading> {
  Timer? _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(DelayedStaticLoading.delay, () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.reserveSpace) {
      return _visible ? widget.child : const SizedBox.shrink();
    }
    // Reserve the card geometry without exposing phantom accessibility rows
    // or interactive targets during the short delay.
    return Visibility(
      visible: _visible,
      maintainState: true,
      maintainAnimation: true,
      maintainSize: true,
      child: widget.child,
    );
  }
}

/// Two representative photo-card shapes, not invented houses. The photo
/// geometry is shared with real discovery cards, including wide-screen cap.
/// No fake text, image providers, Hero tags, blur or painted animation.
class CatalogueSkeletonCards extends StatelessWidget {
  const CatalogueSkeletonCards({
    super.key,
    this.label = 'Загружаю карточки зданий…',
  });

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    liveRegion: true,
    excludeSemantics: true,
    child: const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_CatalogueSkeletonCard(), _CatalogueSkeletonCard()],
    ),
  );
}

class _CatalogueSkeletonCard extends StatelessWidget {
  const _CatalogueSkeletonCard();

  Widget _bar(
    BuildContext context,
    Color color,
    double width,
    double fontSize,
  ) => FractionallySizedBox(
    widthFactor: width,
    alignment: Alignment.centerLeft,
    child: SizedBox(
      height: MediaQuery.textScalerOf(context).scale(fontSize) * .8,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(5),
        ),
      ),
    ),
  );

  Widget _metadata(BuildContext context, Color bar) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      _bar(context, bar, .72, 19),
      const SizedBox(height: 6),
      _bar(context, bar, .82, 15),
      const SizedBox(height: 6),
      _bar(context, bar, .35, 14),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = colors == null ? scheme.surfaceContainerHighest : colors.fill;
    final bar = (colors?.label ?? scheme.onSurface).withValues(
      alpha: MediaQuery.highContrastOf(context) ? .45 : dark ? .22 : .16,
    );
    if (colors == null) {
      // Matches HouseCard's feed inset, card margin, capped width and photo.
      return Padding(
        key: const ValueKey('catalogue-skeleton-card'),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: SafeArea(
          top: false,
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: SizedBox(
                  width: double.infinity,
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    child: LayoutBuilder(
                      builder: (context, box) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            key: const ValueKey('catalogue-skeleton-photo'),
                            height: discoveryPhotoHeight(box.maxWidth),
                            child: ColoredBox(color: color),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 12, 14),
                            child: _metadata(context, bar),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    // Glass discovery photo keeps its panel under large accessibility text.
    final separate = MediaQuery.textScalerOf(context).scale(19) > 25;
    Widget panel() => Container(
      decoration: BoxDecoration(
        color: colors.glass,
        borderRadius: BorderRadius.circular(24),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: _metadata(context, bar),
    );
    return Padding(
      key: const ValueKey('catalogue-skeleton-card'),
      padding: const EdgeInsets.only(bottom: 18),
      child: LayoutBuilder(
        builder: (context, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              key: const ValueKey('catalogue-skeleton-photo'),
              height: discoveryPhotoHeight(box.maxWidth),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(32),
                    ),
                  ),
                  if (!separate)
                    Positioned(left: 10, right: 10, bottom: 10, child: panel()),
                ],
              ),
            ),
            if (separate)
              Padding(padding: const EdgeInsets.only(top: 6), child: panel()),
          ],
        ),
      ),
    );
  }
}

/// A compact, honest phase label for quick non-card reads. Never pulses.
class StaticLoadingLabel extends StatelessWidget {
  const StaticLoadingLabel(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Text(label),
    ),
  );
}
