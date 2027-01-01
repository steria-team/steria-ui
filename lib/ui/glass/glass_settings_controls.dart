import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/ui/widgets/map_style_visuals.dart';

import 'glass_surface.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';

String glassMapStyleName(SteriaMapStyle style) => switch (style) {
  SteriaMapStyle.osm => 'OpenStreetMap',
  SteriaMapStyle.paper => 'Бумага',
  SteriaMapStyle.calm => 'Спокойная',
  SteriaMapStyle.plan => 'План',
};

class GlassThemeSettings extends StatelessWidget {
  const GlassThemeSettings({super.key});
  static const _options = {
    ThemeMode.system: 'Авто',
    ThemeMode.light: 'Светлая',
    ThemeMode.dark: 'Тёмная',
  };
  @override
  Widget build(BuildContext context) {
    final appearance = context.watch<AppearanceCubit>();
    return LayoutBuilder(
      builder: (context, constraints) {
        if (MediaQuery.textScalerOf(context).scale(15) > 22 ||
            constraints.maxWidth < 260) {
          return Column(
            children: [
              for (final entry in _options.entries)
                RadioListTile<ThemeMode>(
                  title: Text(entry.value),
                  value: entry.key,
                  groupValue: appearance.state.themeMode,
                  onChanged: (mode) {
                    if (mode != null) appearance.setThemeMode(mode);
                  },
                ),
            ],
          );
        }
        return GlassSegments<ThemeMode>(
          options: _options,
          value: appearance.state.themeMode,
          onChanged: appearance.setThemeMode,
        );
      },
    );
  }
}

class GlassDesignSettings extends StatelessWidget {
  const GlassDesignSettings({super.key});
  @override
  Widget build(BuildContext context) {
    final appearance = context.watch<AppearanceCubit>();
    return _ChoiceLayout(
      children: [
        for (final design in AppDesign.values)
          _Choice(
            key: ValueKey('settings-design-${design.name}'),
            label: design == AppDesign.glass ? 'Liquid Glass' : 'Классический',
            selected: appearance.state.design == design,
            onTap: () => appearance.setDesign(design),
            child: _DesignSample(design: design),
          ),
      ],
    );
  }
}

class _DesignSample extends StatelessWidget {
  const _DesignSample({required this.design});
  final AppDesign design;
  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    final glass = design == AppDesign.glass;
    return SizedBox(
      width: 76,
      height: 72,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(glass ? 14 : 10),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.background,
            gradient: glass
                ? LinearGradient(colors: [colors.blobs[0], colors.blobs[1]])
                : null,
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < 2; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Container(
                      height: 16,
                      decoration: BoxDecoration(
                        color: colors.glass.withValues(alpha: glass ? .7 : 1),
                        border: glass
                            ? null
                            : Border.all(color: colors.separator, width: .5),
                        borderRadius: BorderRadius.circular(glass ? 7 : 2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Local representative swatches; selecting a style never fetches map tiles.
class GlassMapStyleSettings extends StatelessWidget {
  const GlassMapStyleSettings({super.key});
  @override
  Widget build(BuildContext context) {
    final appearance = context.watch<AppearanceCubit>();
    return _ChoiceLayout(
      children: [
        for (final style in [
          SteriaMapStyle.osm,
          SteriaMapStyle.paper,
          SteriaMapStyle.calm,
          SteriaMapStyle.plan,
        ])
          _Choice(
            key: ValueKey('map-style-${style.name}'),
            label: glassMapStyleName(style),
            selected: appearance.state.mapStyle == style,
            onTap: () => appearance.setMapStyle(style),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: 70,
                width: double.infinity,
                child: _MapSample(style: style),
              ),
            ),
          ),
      ],
    );
  }
}

class GlassMapStylePreview extends StatelessWidget {
  const GlassMapStylePreview({super.key});
  @override
  Widget build(BuildContext context) {
    final style = context.select((AppearanceCubit c) => c.state.mapStyle);
    final colors = GlassColors.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: SizedBox(
        height: 176,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeSemantics(child: _MapSample(style: style)),
            Positioned(
              top: 12,
              left: 12,
              right: 12,
              child: Align(
                alignment: Alignment.topLeft,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.glass,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    child: Text(
                      'Предпросмотр стиля',
                      style: TextStyle(
                        color: colors.secondaryLabel,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: GlassSurface(
                radius: 18,
                blur: false,
                minTint: .85,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 11,
                ),
                child: Row(
                  children: [
                    Icon(CupertinoIcons.map, color: colors.accent, size: 20),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        glassMapStyleName(style),
                        style: TextStyle(
                          color: colors.label,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceLayout extends StatelessWidget {
  const _ChoiceLayout({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns =
          constraints.maxWidth < 245 ||
              MediaQuery.textScalerOf(context).scale(14) > 22
          ? 1
          : 2;
      final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        button: true,
        label: label,
        child: Pressable(
          onTap: onTap,
          scale: 1,
          highlight: true,
          child: ExcludeSemantics(
            child: Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: colors.glass.withValues(alpha: .55),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: selected ? colors.accent : colors.separator,
                  width: selected ? 2 : 1,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  child,
                  const SizedBox(height: 9),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (selected) ...[
                        Icon(
                          CupertinoIcons.check_mark,
                          color: colors.accent,
                          size: 15,
                        ),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colors.label, fontSize: 14),
                        ),
                      ),
                    ],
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

class _MapSample extends StatelessWidget {
  const _MapSample({required this.style});
  final SteriaMapStyle style;
  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _MapSamplePainter(
        style,
        Theme.of(context).brightness == Brightness.dark,
      ),
    ),
  );
}

class _MapSamplePainter extends CustomPainter {
  const _MapSamplePainter(this.style, this.dark);
  final SteriaMapStyle style;
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    final swatch = mapSwatch(style, dark);
    final feature = mapCategoryStyle(style, true, dark);
    canvas.save();
    canvas.scale(size.width / 340, size.height / 170);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 340, 170),
      Paint()..color = swatch.land,
    );
    canvas.drawPath(
      Path()
        ..moveTo(48, -20)
        ..cubicTo(105, 5, 28, 65, 66, 94)
        ..cubicTo(88, 120, 90, 161, 68, 193),
      Paint()
        ..color = swatch.water
        ..style = PaintingStyle.stroke
        ..strokeWidth = 49,
    );
    final road = Paint()
      ..color = swatch.road
      ..strokeWidth = 14;
    for (final x in [120.0, 237.0])
      canvas.drawLine(Offset(x, 0), Offset(x, 170), road);
    for (final y in [47.0, 118.0])
      canvas.drawLine(Offset(87, y), Offset(340, y), road);
    const buildings = [
      Rect.fromLTWH(140, 7, 34, 27),
      Rect.fromLTWH(185, 9, 32, 25),
      Rect.fromLTWH(250, 6, 33, 28),
      Rect.fromLTWH(294, 6, 32, 28),
      Rect.fromLTWH(138, 63, 37, 39),
      Rect.fromLTWH(188, 64, 31, 39),
      Rect.fromLTWH(249, 63, 34, 40),
      Rect.fromLTWH(296, 63, 30, 40),
      Rect.fromLTWH(139, 133, 78, 28),
      Rect.fromLTWH(251, 133, 76, 28),
    ];
    for (final rect in buildings)
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        Paint()..color = swatch.building,
      );
    final selected = RRect.fromRectAndRadius(
      buildings[4],
      const Radius.circular(4),
    );
    canvas.drawRRect(
      selected,
      Paint()..color = feature.color.withValues(alpha: feature.fill),
    );
    canvas.drawRRect(
      selected,
      Paint()
        ..color = feature.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MapSamplePainter old) =>
      old.style != style || old.dark != dark;
}
