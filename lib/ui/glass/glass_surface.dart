import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/appearance/appearance.dart';

import 'glass_shadow.dart';
import 'glass_theme.dart';

/// A pane of iOS 27 style glass: diffused backdrop, tint, bright specular rim
/// and a darkened outer edge.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.radius = 28,
    this.padding = EdgeInsets.zero,
    this.blur = true,
    this.backdrop,
    this.shadow = true,
    this.minTint = 0,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;

  /// Turn off for panes that only ever lie on the smooth page background:
  /// the result looks the same and costs no backdrop pass.
  final bool blur;

  /// What lies behind the pane, already diffused. Use it over content that
  /// never moves under the pane: it replaces the backdrop pass of [blur],
  /// which is redone in every frame.
  final Widget? backdrop;
  final bool shadow;

  /// Lower limit of the tint, for panes with much text over busy content.
  final double minTint;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    final setting = context.select(
      (AppearanceCubit cubit) => cubit.state.glassTint,
    );
    final highContrast = MediaQuery.highContrastOf(context);
    final tint = highContrast ? 1.0 : setting.clamp(minTint, 1.0);
    final borderRadius = BorderRadius.circular(radius);

    Widget pane = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            colors.glass.withValues(
              alpha: highContrast ? 1 : lerpDouble(0.22, 0.94, tint),
            ),
            colors.glass.withValues(
              alpha: highContrast ? 1 : lerpDouble(0.10, 0.88, tint),
            ),
          ],
        ),
      ),
      child: Padding(padding: padding, child: child),
    );
    if (!highContrast && backdrop != null) {
      pane = Stack(
        children: [
          Positioned.fill(child: backdrop!),
          pane,
        ],
      );
    } else if (blur && !highContrast) {
      pane = BackdropFilter(filter: glassFilter(glassSigma(tint)), child: pane);
    }

    return CustomPaint(
      painter: shadow
          ? GlassShadowPainter(
              radius: radius,
              color: colors.shadow,
              pixelRatio: MediaQuery.devicePixelRatioOf(context),
            )
          : null,
      foregroundPainter: _RimPainter(
        radius: radius,
        highlight: colors.highlight,
        edge: colors.edge,
      ),
      child: ClipRRect(borderRadius: borderRadius, child: pane),
    );
  }
}

/// Blur radius of the glass for a tint from 0 to 1.
double glassSigma(double tint) => lerpDouble(5, 26, tint)!;

/// Blur that also makes the colours behind the glass livelier.
ImageFilter glassFilter(double sigma) {
  const s = 1.5;
  const r = 0.2126 * (1 - s), g = 0.7152 * (1 - s), b = 0.0722 * (1 - s);
  return ImageFilter.compose(
    outer: const ColorFilter.matrix([
      r + s, g, b, 0, 0, //
      r, g + s, b, 0, 0, //
      r, g, b + s, 0, 0, //
      0, 0, 0, 1, 0,
    ]),
    inner: ImageFilter.blur(
      sigmaX: sigma,
      sigmaY: sigma,
      tileMode: TileMode.mirror,
    ),
  );
}

class _RimPainter extends CustomPainter {
  const _RimPainter({
    required this.radius,
    required this.highlight,
    required this.edge,
  });

  final double radius;
  final Color highlight;
  final Color edge;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.drawRRect(
      shape.inflate(0.25),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75
        ..color = edge,
    );
    // Light falls from the top left and leaves through the opposite corner.
    canvas.drawRRect(
      shape.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            highlight,
            highlight.withValues(alpha: highlight.a * 0.15),
            highlight.withValues(alpha: highlight.a * 0.15),
            highlight.withValues(alpha: highlight.a * 0.7),
          ],
          stops: const [0, 0.35, 0.7, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_RimPainter old) =>
      old.radius != radius || old.highlight != highlight || old.edge != edge;
}
