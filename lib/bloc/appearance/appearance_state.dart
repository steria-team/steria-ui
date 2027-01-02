import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart' show ThemeMode;

/// [glass] is the iOS 27 style interface, [classic] is the one before 2.0.
enum AppDesign { glass, classic }

/// Keep the existing map as the default until the owner selects a new one.
enum SteriaMapStyle { paper, calm, plan, osm }

enum MapHomeMarkers { illustrations, photos, none }

class AppearanceState extends Equatable {
  const AppearanceState({
    this.design = AppDesign.glass,
    this.themeMode = ThemeMode.system,
    this.glassTint = 0.5,
    this.animations = true,
    this.mapStyle = SteriaMapStyle.osm,
    this.mapHome = false,
    this.homeMarkers = MapHomeMarkers.illustrations,
    this.homeLabels = true,
    this.homePhotosOnly = false,
  });

  final AppDesign design;
  final SteriaMapStyle mapStyle;
  final bool mapHome;
  final MapHomeMarkers homeMarkers;
  final bool homeLabels;
  final bool homePhotosOnly;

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
    SteriaMapStyle? mapStyle,
    bool? mapHome,
    MapHomeMarkers? homeMarkers,
    bool? homeLabels,
    bool? homePhotosOnly,
  }) {
    return AppearanceState(
      design: design ?? this.design,
      themeMode: themeMode ?? this.themeMode,
      glassTint: glassTint ?? this.glassTint,
      animations: animations ?? this.animations,
      mapStyle: mapStyle ?? this.mapStyle,
      mapHome: mapHome ?? this.mapHome,
      homeMarkers: homeMarkers ?? this.homeMarkers,
      homeLabels: homeLabels ?? this.homeLabels,
      homePhotosOnly: homePhotosOnly ?? this.homePhotosOnly,
    );
  }

  @override
  List<Object?> get props => [
    design,
    themeMode,
    glassTint,
    animations,
    mapStyle,
    mapHome,
    homeMarkers,
    homeLabels,
    homePhotosOnly,
  ];
}
