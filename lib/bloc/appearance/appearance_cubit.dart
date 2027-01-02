import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'appearance_state.dart';

/// Holds the look of the app and remembers it between launches.
class AppearanceCubit extends Cubit<AppearanceState> {
  AppearanceCubit([this._prefs])
    : _chosenStyle = _style(_prefs),
      super(_read(_prefs));

  static const _designKey = 'appearance.design';
  static const _themeKey = 'appearance.themeMode';
  static const _tintKey = 'appearance.glassTint';
  static const _motionKey = 'appearance.animations';
  static const _mapStyleKey = 'appearance.mapStyle';
  static const _mapHomeKey = 'appearance.mapHome';
  static const _markersKey = 'appearance.homeMarkers';
  static const _photosOnlyKey = 'appearance.homePhotosOnly';
  static const _labelsKey = 'appearance.homeLabels';
  SteriaMapStyle? _chosenStyle;

  static SteriaMapStyle? _style(SharedPreferences? prefs) =>
      SteriaMapStyle.values.asNameMap()[prefs?.get(_mapStyleKey)];

  static SteriaMapStyle _defaultStyle(bool mapHome) =>
      mapHome ? SteriaMapStyle.calm : SteriaMapStyle.osm;

  /// Null when the storage is unavailable; the choice then lasts until exit.
  final SharedPreferences? _prefs;

  /// Never throws: a blocked storage must not stop the app from starting.
  static Future<AppearanceCubit> load() async {
    try {
      return AppearanceCubit(await SharedPreferences.getInstance());
    } catch (_) {
      return AppearanceCubit();
    }
  }

  static AppearanceState _read(SharedPreferences? prefs) {
    const defaults = AppearanceState();
    if (prefs == null) return defaults;
    final design = prefs.get(_designKey);
    final theme = prefs.get(_themeKey);
    final tint = prefs.get(_tintKey);
    final animations = prefs.get(_motionKey);
    final mapHome = prefs.get(_mapHomeKey) == true;
    return AppearanceState(
      design: AppDesign.values.asNameMap()[design] ?? defaults.design,
      mapStyle: _style(prefs) ?? _defaultStyle(mapHome),
      mapHome: mapHome,
      homeMarkers:
          MapHomeMarkers.values.asNameMap()[prefs.get(_markersKey)] ??
          defaults.homeMarkers,
      homeLabels: prefs.get(_labelsKey) != false,
      homePhotosOnly: prefs.get(_photosOnlyKey) == true,
      animations: animations is bool ? animations : defaults.animations,
      themeMode: ThemeMode.values.asNameMap()[theme] ?? defaults.themeMode,
      glassTint: tint is num
          ? tint.toDouble().clamp(0.0, 1.0)
          : defaults.glassTint,
    );
  }

  void setDesign(AppDesign design) {
    emit(state.copyWith(design: design));
    _save((prefs) => prefs.setString(_designKey, design.name));
  }

  Future<void> setMapStyle(SteriaMapStyle style) async {
    if (_chosenStyle == style) return;
    _chosenStyle = style;
    emit(state.copyWith(mapStyle: style));
    await _save((prefs) => prefs.setString(_mapStyleKey, style.name));
  }

  void setThemeMode(ThemeMode mode) {
    emit(state.copyWith(themeMode: mode));
    _save((prefs) => prefs.setString(_themeKey, mode.name));
  }

  Future<void> setMapHome(bool enabled) async {
    if (state.mapHome == enabled) return;
    emit(
      state.copyWith(
        mapHome: enabled,
        mapStyle: _chosenStyle ?? _defaultStyle(enabled),
      ),
    );
    await _save((prefs) => prefs.setBool(_mapHomeKey, enabled));
  }

  Future<void> setHomeMarkers(MapHomeMarkers markers) async {
    if (state.homeMarkers == markers) return;
    emit(state.copyWith(homeMarkers: markers));
    await _save((prefs) => prefs.setString(_markersKey, markers.name));
  }

  Future<void> setHomeLabels(bool enabled) async {
    if (state.homeLabels == enabled) return;
    emit(state.copyWith(homeLabels: enabled));
    await _save((prefs) => prefs.setBool(_labelsKey, enabled));
  }

  Future<void> setHomePhotosOnly(bool enabled) async {
    if (state.homePhotosOnly == enabled) return;
    emit(state.copyWith(homePhotosOnly: enabled));
    await _save((prefs) => prefs.setBool(_photosOnlyKey, enabled));
  }

  Future<void> setAnimations(bool enabled) async {
    emit(state.copyWith(animations: enabled));
    await _save((prefs) => prefs.setBool(_motionKey, enabled));
  }

  /// Applies the tint at once; call [saveGlassTint] when the drag ends.
  void setGlassTint(double tint) => emit(state.copyWith(glassTint: tint));

  void saveGlassTint() =>
      _save((prefs) => prefs.setDouble(_tintKey, state.glassTint));

  Future<void> _save(Future<bool> Function(SharedPreferences) write) async {
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      await write(prefs);
    } catch (_) {
      // The choice still applies until the app is closed.
    }
  }
}
