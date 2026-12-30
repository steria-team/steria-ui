import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart' show ThemeMode;

/// [glass] is the iOS 27 style interface, [classic] is the one before 2.0.
enum AppDesign { glass, classic }

class AppearanceState extends Equatable {
  const AppearanceState({
    this.design = AppDesign.glass,
    this.themeMode = ThemeMode.system,
    this.glassTint = 0.5,
  });

  final AppDesign design;

  /// Used by the glass design only.
  final ThemeMode themeMode;

  /// 0 is the clearest glass, 1 is the most tinted one.
  final double glassTint;

  AppearanceState copyWith({
    AppDesign? design,
    ThemeMode? themeMode,
    double? glassTint,
  }) {
    return AppearanceState(
      design: design ?? this.design,
      themeMode: themeMode ?? this.themeMode,
      glassTint: glassTint ?? this.glassTint,
    );
  }

  @override
  List<Object?> get props => [design, themeMode, glassTint];
}
