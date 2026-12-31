import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart' show ThemeMode;

/// [glass] is the iOS 27 style interface, [classic] is the one before 2.0.
enum AppDesign { glass, classic }

class AppearanceState extends Equatable {
  const AppearanceState({
    this.design = AppDesign.glass,
    this.themeMode = ThemeMode.system,
    this.glassTint = 0.5,
    this.animations = true,
  });

  final AppDesign design;

  /// Shared across Glass and Classic; system follows the platform theme.
  final ThemeMode themeMode;

  /// 0 is the clearest glass, 1 is the most tinted one.
  final double glassTint;

  /// Optional interface motion; OS Reduce Motion always takes precedence.
  final bool animations;

  AppearanceState copyWith({
    AppDesign? design,
    ThemeMode? themeMode,
    double? glassTint,
    bool? animations,
  }) {
    return AppearanceState(
      design: design ?? this.design,
      themeMode: themeMode ?? this.themeMode,
      glassTint: glassTint ?? this.glassTint,
      animations: animations ?? this.animations,
    );
  }

  @override
  List<Object?> get props => [design, themeMode, glassTint, animations];
}
