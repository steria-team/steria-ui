import 'package:flutter/material.dart';

abstract class Theme {
  String get name;
  TextStyle get textStyle;
  Color get mainColor;
  Color get secondColor;
  ThemeData get themeData;
}

enum ThemeType { black, white }

class ThemeBlack implements Theme {
  @override
  final String name = 'Black';
  @override
  final TextStyle textStyle = TextStyle();
  @override
  final Color mainColor = Colors.white70;
  @override
  final Color secondColor = Colors.grey;
  @override
  final ThemeData themeData = ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.lightBlue),
    scaffoldBackgroundColor: Colors.grey,
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.purple,
        backgroundColor: Colors.blue,
      ),
    ),
  );
}

/// The Classic layout stays unchanged; the dark palette uses the same blue
/// accent and Material contrast pairs instead of placing dark text on grey.
ThemeData classicDarkThemeData() {
  final colors = ColorScheme.fromSeed(
    seedColor: Colors.lightBlue,
    brightness: Brightness.dark,
  );
  return ThemeData(
    colorScheme: colors,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: colors.surface,
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.onPrimaryContainer,
        backgroundColor: colors.primaryContainer,
        side: BorderSide(color: colors.outline),
      ),
    ),
  );
}

Theme getThemeByType(ThemeType themeType) {
  if (themeType == ThemeType.black) {
    return ThemeBlack();
  } else {
    throw Exception('Theme not found');
  }
}
