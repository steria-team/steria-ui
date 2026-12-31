import 'package:flutter/cupertino.dart' show CupertinoColors;
import 'package:flutter/material.dart';
import 'package:steriaf/ui/widgets/steria_motion.dart';
import 'package:steriaf/ui/widgets/press_feedback.dart';

/// Colours of the glass design that Material's [ColorScheme] has no place for.
@immutable
class GlassColors extends ThemeExtension<GlassColors> {
  const GlassColors({
    required this.background,
    required this.blobs,
    required this.label,
    required this.secondaryLabel,
    required this.separator,
    required this.accent,
    required this.glass,
    required this.fill,
    required this.highlight,
    required this.edge,
    required this.shadow,
  });

  final Color background;
  final List<Color> blobs;
  final Color label;
  final Color secondaryLabel;
  final Color separator;
  final Color accent;

  /// Opaque tint of the glass; its opacity comes from the tint setting.
  final Color glass;

  /// Selection inside a glass control.
  final Color fill;
  final Color highlight;

  /// The darkened outline that separates iOS 27 glass from the content.
  final Color edge;
  final Color shadow;

  static const light = GlassColors(
    background: Color(0xFFEFF1F8),
    blobs: [Color(0xFF8EC5FF), Color(0xFFD9B8FF), Color(0xFFFFD0B5)],
    label: Color(0xFF0B0B0F),
    secondaryLabel: Color(0xB33C3C43),
    separator: Color(0x293C3C43),
    accent: Color(0xFF0068D9),
    glass: Color(0xFFFFFFFF),
    fill: Color(0x17000000),
    highlight: Color(0xFFFFFFFF),
    edge: Color(0x24000000),
    shadow: Color(0x24101840),
  );

  static const dark = GlassColors(
    background: Color(0xFF07080D),
    blobs: [Color(0xFF123F7A), Color(0xFF46237A), Color(0xFF6B2F3A)],
    label: Color(0xFFFFFFFF),
    secondaryLabel: Color(0xB3EBEBF5),
    separator: Color(0x38EBEBF5),
    accent: Color(0xFF4DA3FF),
    glass: Color(0xFF23252E),
    fill: Color(0x26FFFFFF),
    highlight: Color(0x8CFFFFFF),
    edge: Color(0x80000000),
    shadow: Color(0x66000000),
  );

  static GlassColors of(BuildContext context) =>
      Theme.of(context).extension<GlassColors>()!;

  @override
  GlassColors copyWith() => this;

  @override
  GlassColors lerp(GlassColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return GlassColors(
      background: mix(background, other.background),
      blobs: [
        for (var i = 0; i < blobs.length; i++) mix(blobs[i], other.blobs[i]),
      ],
      label: mix(label, other.label),
      secondaryLabel: mix(secondaryLabel, other.secondaryLabel),
      separator: mix(separator, other.separator),
      accent: mix(accent, other.accent),
      glass: mix(glass, other.glass),
      fill: mix(fill, other.fill),
      highlight: mix(highlight, other.highlight),
      edge: mix(edge, other.edge),
      shadow: mix(shadow, other.shadow),
    );
  }
}

ThemeData glassThemeData(Brightness brightness) {
  final colors = brightness == Brightness.light
      ? GlassColors.light
      : GlassColors.dark;
  final base = ThemeData(
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(
      seedColor: CupertinoColors.systemBlue,
      brightness: brightness,
    ),
    scaffoldBackgroundColor: colors.background,
    extensions: [colors],
  );
  final plain = ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(44, 44)),
    splashFactory: NoSplash.splashFactory,
    animationDuration: SteriaMotion.pressOut,
    backgroundBuilder: steriaButtonFeedback,
    shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
    foregroundColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.disabled)
        ? colors.secondaryLabel : colors.accent),
  );
  return base.copyWith(
    textButtonTheme: TextButtonThemeData(style: plain),
    outlinedButtonTheme: OutlinedButtonThemeData(style: plain.copyWith(
      side: WidgetStateProperty.resolveWith((states) => BorderSide(color: states.contains(WidgetState.disabled) ? colors.separator : colors.accent.withValues(alpha:.38))),
    )),
    filledButtonTheme: FilledButtonThemeData(style: plain.copyWith(
      foregroundColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.disabled) ? colors.secondaryLabel : brightness == Brightness.dark ? Colors.black : Colors.white),
      backgroundColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.disabled) ? colors.fill : colors.accent),
    )),
    iconButtonTheme: IconButtonThemeData(style: plain),
    textTheme: base.textTheme.apply(
      bodyColor: colors.label,
      displayColor: colors.label,
    ),
  );
}

/// Motion shared by the glass design.
abstract final class GlassMotion {
  static const curve = SteriaMotion.curve;
  static final spring = SteriaMotion.flingSpring;

  /// [duration], or zero when the system asks to reduce motion.
  static Duration of(BuildContext context, int milliseconds) =>
      SteriaMotion.movement(context, Duration(milliseconds: milliseconds.clamp(0,350).toInt()));
}
