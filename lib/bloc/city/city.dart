import 'dart:async';
import 'dart:convert';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:steriaf/bloc/house/house_repository.dart';
import 'package:steriaf/bloc/house/house_data.dart';

class City {
  const City({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
    required this.zoom,
    required this.bounds,
    this.footprints = false,
  });

  factory City.fromJson(Map<String, dynamic> json) => City(
    id: json['id'] as String,
    name: json['name'] as String,
    lat: (json['lat'] as num).toDouble(),
    lon: (json['lon'] as num).toDouble(),
    zoom: (json['zoom'] as num).toDouble(),
    bounds: (json['bounds'] as List).map((v) => (v as num).toDouble()).toList(),
    footprints: json['footprints'] == true,
  );

  final String id, name;
  final double lat, lon, zoom;
  final List<double> bounds;
  final bool footprints;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'lat': lat,
    'lon': lon,
    'zoom': zoom,
    'bounds': bounds,
    'footprints': footprints,
  };

  static const spb = City(
    id: 'spb',
    name: 'Санкт-Петербург',
    lat: 59.9343,
    lon: 30.3351,
    zoom: 13,
    bounds: [29.4, 59.55, 31.0, 60.25],
  );
}

enum ResearchAccuracy {
  strict('Строгая', 'Только независимо подтверждённые сведения.'),
  balanced(
    'Сбалансированная',
    'Подтверждённые факты и отдельно отмеченные, найденные ИИ сведения.',
  ),
  expanded(
    'Расширенная',
    'Больше подходящих сведений с пометкой ИИ и источником; проверка идентичности остаётся строгой.',
  );

  const ResearchAccuracy(this.title, this.description);
  final String title, description;
}

class CityCubit extends Cubit<City> {
  CityCubit([this._prefs]) : super(City.spb) {
    try {
      _enabled = _prefs?.getBool(_enabledKey) ?? true;
      _hiddenTreasures = _prefs?.getBool(_treasuresKey) ?? false;
      _accuracy =
          ResearchAccuracy.values.asNameMap()[_prefs?.getString(
            _accuracyKey,
          )] ??
          ResearchAccuracy.balanced;
      _remembered = _prefs?.getString(_cityKey) ?? 'spb';
      final raw = _prefs?.getString(_catalogKey);
      if (raw != null) {
        _cities = _parse(json.decode(raw));
        _available = _cities.any((city) => city.id != 'spb' || city.footprints);
      }
      final selected = _cities.where((it) => it.id == _remembered).firstOrNull;
      if (_enabled && selected != null) emit(selected);
    } catch (_) {
      _cities = const [City.spb];
      _available = false;
    }
  }
  static const _cityKey = 'location.city';
  static const _catalogKey = 'location.cities';
  static const _enabledKey = 'location.enabled';
  static const _treasuresKey = 'location.hidden_treasures_beta';
  static const _accuracyKey = 'location.research_accuracy';
  final SharedPreferences? _prefs;
  List<City> _cities = const [City.spb];
  List<City> get cities => List.unmodifiable(_cities);
  bool _available = false;
  bool _enabled = true;
  bool _hiddenTreasures = false;
  bool get hiddenTreasures => _hiddenTreasures;
  ResearchAccuracy _accuracy = ResearchAccuracy.balanced;
  ResearchAccuracy get accuracy => _accuracy;
  String _remembered = 'spb';
  bool get enabled => _enabled;
  bool get showControls => _enabled && _available;
  bool get available => _available;
  Future<List<City>>? _refreshing;

  List<HouseData>? samuiFeedCache;
  final _feedChanges = StreamController<void>.broadcast();
  Stream<void> get feedChanges => _feedChanges.stream;
  void notifyFeedChanged() {
    if (!isClosed && _enabled && state.id == 'samui') _feedChanges.add(null);
  }

  @override
  Future<void> close() async {
    await _feedChanges.close();
    await super.close();
  }

  static Future<CityCubit> load() async {
    try {
      return CityCubit(await SharedPreferences.getInstance());
    } catch (_) {
      return CityCubit();
    }
  }

  static List<City> _parse(dynamic body) {
    final cities = [
      for (final item in body['cities'] as List)
        City.fromJson(item as Map<String, dynamic>),
    ];
    return cities
        .where(
          (city) =>
              city.bounds.length == 4 &&
              city.bounds.every((value) => value.isFinite) &&
              city.bounds[0] >= -180 &&
              city.bounds[2] <= 180 &&
              city.bounds[1] >= -85 &&
              city.bounds[3] <= 85 &&
              city.bounds[0] < city.bounds[2] &&
              city.bounds[1] < city.bounds[3] &&
              city.lat >= city.bounds[1] &&
              city.lat <= city.bounds[3] &&
              city.lon >= city.bounds[0] &&
              city.lon <= city.bounds[2] &&
              city.zoom >= 10 &&
              city.zoom <= 19,
        )
        .toList();
  }

  Future<List<City>> refresh() => !_enabled
      ? Future.value(cities)
      : _refreshing ??= _request().whenComplete(() {
          _refreshing = null;
        });

  Future<List<City>> _request() async {
    try {
      final res = await http
          .get(Uri.parse('${HouseRepository.baseUrl}/v1/cities'))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 404) {
        _available = false;
        _cities = const [City.spb];
      } else if (res.statusCode == 200) {
        final found = _parse(json.decode(utf8.decode(res.bodyBytes)));
        if (found.isNotEmpty) {
          _available = true;
          _cities = found;
        }
      } else {
        return cities;
      }
      final next =
          _cities.where((it) => it.id == _remembered).firstOrNull ??
          _cities.where((it) => it.id == 'spb').firstOrNull ??
          _cities.first;
      if (!isClosed) emit(City.fromJson((_enabled ? next : City.spb).toJson()));
      try {
        await _prefs?.setString(
          _catalogKey,
          json.encode({'cities': _cities.map((it) => it.toJson()).toList()}),
        );
      } catch (_) {}
    } catch (_) {
      // Preserve the last known catalog offline.
    }
    return cities;
  }

  Future<void> setEnabled(bool enabled) async {
    if (_enabled == enabled || isClosed) return;
    _enabled = enabled;
    final selected =
        _cities.where((it) => it.id == _remembered).firstOrNull ?? City.spb;
    emit(City.fromJson((enabled ? selected : City.spb).toJson()));
    try {
      await _prefs?.setBool(_enabledKey, enabled);
    } catch (_) {}
    if (enabled) await refresh();
  }

  Future<void> setHiddenTreasures(bool enabled) async {
    if (_hiddenTreasures == enabled || isClosed) return;
    _hiddenTreasures = enabled;
    // Preserve selected city; changing this independent preference cannot
    // start research or switch the old city/map mode on.
    emit(City.fromJson(state.toJson()));
    try {
      await _prefs?.setBool(_treasuresKey, enabled);
    } catch (_) {}
  }

  Future<void> setResearchAccuracy(ResearchAccuracy accuracy) async {
    if (_accuracy == accuracy || isClosed) return;
    _accuracy = accuracy;
    emit(City.fromJson(state.toJson()));
    try {
      await _prefs?.setString(_accuracyKey, accuracy.name);
    } catch (_) {}
  }

  Future<void> choose(City city) async {
    if (!_enabled || !_cities.any((it) => it.id == city.id) || isClosed) return;
    _remembered = city.id;
    emit(city);
    try {
      await _prefs?.setString(_cityKey, city.id);
    } catch (_) {}
  }
}
