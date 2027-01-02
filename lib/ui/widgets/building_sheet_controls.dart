import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

import 'press_feedback.dart';
import 'steria_motion.dart';

/// Sizes that the floating card and the full screen of a building share, so
/// that one turns into the other without a jump.
abstract final class BuildingSheetMetrics {
  /// Glass around the picture of the floating card.
  static const pictureInset = 9.0;
  static const pictureRadius = 30.0;

  /// The sheet of facts covers this much of the picture on the full screen.
  static const overlap = 38.0;
  static const button = 44.0;

  /// Free space over the title: on the card, on the full screen.
  static const titleTop = 13.0, fullTitleTop = 23.0;

  static double headerTop(BuildContext context) =>
      math.max(MediaQuery.paddingOf(context).top, 10);
  /// The sheet of facts is white in the light glass design, as in the mock-up.
  static Color page(BuildContext context) {
    final theme = Theme.of(context);
    final glass = theme.extension<GlassColors>();
    if (glass == null) return theme.colorScheme.surface;
    return theme.brightness == Brightness.light ? Colors.white : glass.background;
  }

  static double headerHeight(BuildContext context) =>
      headerTop(context) + button + 8;

  /// The visible part of the picture on the full screen.
  static double fullPicture(BuildContext context) => math.max(
    MediaQuery.sizeOf(context).height * .43,
    headerHeight(context) + 60,
  );
}

/// The round buttons over the picture of a building. On the card they are
/// «Нарисовать» and the cross, on the full screen an arrow back, «Нарисовать»
/// and «Поделиться». After scrolling they lie in a plain header with the name.
class BuildingSheetControls extends StatelessWidget {
  const BuildingSheetControls({
    super.key,
    required this.progress,
    required this.title,
    required this.year,
    this.backLabel = 'Назад к карте',
    this.scrolled,
    this.onClose,
    this.onBack,
    this.onDraw,
    this.primaryAction,
    this.onShare,
  });

  /// From 0 on the card to 1 on the full screen.
  final ValueListenable<double> progress;
  final ValueListenable<bool>? scrolled;
  final String title, year, backLabel;
  final VoidCallback? onClose, onBack, onDraw, onShare;
  final Widget Function(bool flat)? primaryAction;

  @override
  Widget build(BuildContext context) {
    final scrolled = this.scrolled;
    if (scrolled == null) return _controls(context, false);
    return ValueListenableBuilder<bool>(
      valueListenable: scrolled,
      builder: (context, value, _) => _controls(context, value),
    );
  }

  Widget _controls(BuildContext context, bool flat) {
    final back = onBack == null ? null : BuildingSheetButton(
      key: const ValueKey('building-sheet-back'), label: backLabel,
      icon: CupertinoIcons.chevron_back, onTap: onBack, flat: flat);
    final draw = onDraw == null ? null : BuildingSheetButton(
      key: const ValueKey('map-building-draw'), label: 'Нарисовать',
      icon: CupertinoIcons.pencil, onTap: onDraw, flat: flat);
    final share = onShare == null ? null : BuildingSheetButton(
      key: const ValueKey('building-share'), label: 'Поделиться',
      icon: CupertinoIcons.share, onTap: onShare, flat: flat);
    final close = onClose == null ? null : BuildingSheetButton(
      key: const ValueKey('map-building-close'), label: 'Закрыть',
      icon: CupertinoIcons.xmark, onTap: onClose);
    final top = BuildingSheetMetrics.headerTop(context);
    return ValueListenableBuilder<double>(
      valueListenable: progress,
      builder: (context, t, _) {
        // Only the buttons of the nearer state exist for a tap or a reader.
        final full = t > .5;
        Widget? shown(Widget? child, bool ofFull) =>
            child == null || full != ofFull ? null
                : Opacity(opacity: ((t - .5).abs() * 2).clamp(0.0, 1.0), child: child);
        final right = [
          ?(primaryAction?.call(flat) ?? draw),
          ?shown(full ? share : close, full),
        ];
        return Stack(children: [
          if (flat) Positioned(top: 0, left: 0, right: 0,
            child: _ScrolledHeader(title: title, year: year)),
          Positioned(
            top: lerpDouble(20, top, t),
            left: 16, right: lerpDouble(21, 16, t),
            height: BuildingSheetMetrics.button,
            child: Row(children: [
              ?shown(back, true),
              const Spacer(),
              for (final (index, button) in right.indexed) ...[
                if (index > 0) const SizedBox(width: 10), button,
              ],
            ]),
          ),
        ]);
      },
    );
  }
}

class _ScrolledHeader extends StatelessWidget {
  const _ScrolledHeader({required this.title, required this.year});
  final String title, year;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<GlassColors>();
    return ExcludeSemantics(child: DecoratedBox(
      key: const ValueKey('building-sheet-scrolled-header'),
      decoration: BoxDecoration(
        color: BuildingSheetMetrics.page(context),
        border: Border(bottom: BorderSide(
          color: colors?.separator ?? theme.colorScheme.outlineVariant)),
      ),
      child: SizedBox(
        height: BuildingSheetMetrics.headerHeight(context),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            114, BuildingSheetMetrics.headerTop(context), 114, 8),
          child: FittedBox(fit: BoxFit.scaleDown, child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.max(60, math.min(640.0, MediaQuery.sizeOf(context).width) - 228)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 17, height: 1.2, fontWeight: FontWeight.w700,
                  color: colors?.label ?? theme.colorScheme.onSurface)),
              Text(year, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, height: 1.2,
                  color: colors?.secondaryLabel ?? theme.colorScheme.onSurfaceVariant)),
            ]),
          )),
        ),
      ),
    ));
  }
}

/// A 44 pt round button, pale over a picture and plain on glass.
class BuildingSheetButton extends StatelessWidget {
  const BuildingSheetButton({super.key, required this.label, required this.icon,
    required this.onTap, this.flat = false, this.onGlass = false});
  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  /// Without the circle, in the header of a scrolled card.
  final bool flat;

  /// A grey circle, where there is no picture behind.
  final bool onGlass;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<GlassColors>();
    final label = colors?.label ?? theme.colorScheme.onSurface;
    final surface = colors?.glass ?? theme.colorScheme.surface;
    return Tooltip(message: this.label, excludeFromSemantics: true,
      child: SteriaPressable(label: this.label, onTap: onTap, scale: .94,
        child: AnimatedContainer(
          duration: SteriaMotion.fade(context),
          width: BuildingSheetMetrics.button, height: BuildingSheetMetrics.button,
          decoration: BoxDecoration(shape: BoxShape.circle,
            color: flat ? surface.withValues(alpha: 0)
                : onGlass ? label.withValues(alpha: .09)
                : surface.withValues(alpha: MediaQuery.highContrastOf(context) ? 1 : .88)),
          child: Icon(icon, size: 21, color: label),
        )));
  }
}

/// Shared single navigation row for architect pages and their in-card step.
class BuildingDetailHeader extends StatelessWidget {
  const BuildingDetailHeader({super.key,required this.title,required this.backLabel,required this.onBack,this.backKey});
  final String title,backLabel;
  final VoidCallback onBack;
  final Key? backKey;
  @override Widget build(BuildContext context){
    final theme=Theme.of(context);final glass=theme.extension<GlassColors>();
    return Padding(padding:EdgeInsets.fromLTRB(14,BuildingSheetMetrics.headerTop(context),14,14),
      child:Row(children:[
        BuildingSheetButton(key:backKey,label:backLabel,icon:CupertinoIcons.chevron_back,onTap:onBack,onGlass:true),
        const SizedBox(width:13),
        Expanded(child:Text(title,style:TextStyle(fontSize:14,fontWeight:FontWeight.w500,
          color:glass?.secondaryLabel??theme.colorScheme.onSurfaceVariant))),
      ]));
  }
}
