import 'dart:async';
import 'dart:convert';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/api/owner_http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:steriaf/bloc/house/house_repository.dart';
import 'package:steriaf/bloc/house/house_data.dart';

import 'city_identity.dart';
import 'package:steriaf/bloc/map/map_filter_model.dart';

class City {
  const City({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
    required this.zoom,
    required this.bounds,
    this.footprints = false,
    this.coverage,
    this.coverageNote,
    this.snapshot,
    this.buildingCount,
    this.researchEnabled,
    this.illustrationEnabled,
    this.photoSearchEnabled,
    this.autoPhotoEnabled,
    this.purposeSearchEnabled,
    this.buildingResearchEnabled,
  });

  factory City.fromJson(Map<String, dynamic> json) => City(
    id: json['id'] as String,
    name: json['name'] as String,
    lat: (json['lat'] as num).toDouble(),
    lon: (json['lon'] as num).toDouble(),
    zoom: (json['zoom'] as num).toDouble(),
    bounds: (json['bounds'] as List).map((v) => (v as num).toDouble()).toList(),
    footprints: json['footprints'] == true,
    coverage: json['coverage'] is String ? json['coverage'] as String : null,
    coverageNote: json['coverage_note'] is String
        ? json['coverage_note'] as String
        : null,
    snapshot: json['snapshot'] is String
        ? DateTime.tryParse(json['snapshot'] as String)
        : null,
    buildingCount:
        json['building_count'] is int && (json['building_count'] as int) >= 0
        ? json['building_count'] as int
        : null,
    researchEnabled: json['research_enabled'] is bool
        ? json['research_enabled'] as bool
        : null,
    buildingResearchEnabled: json['building_research_enabled'] is bool
        ? json['building_research_enabled'] as bool
        : null,
    purposeSearchEnabled: json['purpose_search_enabled'] is bool
        ? json['purpose_search_enabled'] as bool
        : null,
    autoPhotoEnabled: json['auto_photo_enabled'] is bool
        ? json['auto_photo_enabled'] as bool
        : null,
    photoSearchEnabled: json['photo_search_enabled'] is bool
        ? json['photo_search_enabled'] as bool
        : null,
    illustrationEnabled: json['illustration_enabled'] is bool
        ? json['illustration_enabled'] as bool
        : null,
  );

  final String id, name;
  final double lat, lon, zoom;
  final List<double> bounds;
  final bool footprints;
  final String? coverage, coverageNote;
  final DateTime? snapshot;
  final int? buildingCount;
  final bool? researchEnabled,
      illustrationEnabled,
      photoSearchEnabled,
      autoPhotoEnabled,
      purposeSearchEnabled,
      buildingResearchEnabled;
  bool get metropolis => isMetropolis(id);
  static bool isMetropolis(String id) =>
      CityIdentity.importedCities.contains(id);

  /// Localized known coverage, not global claims about all buildings.
  String get coverageLabel => switch (id) {
    'msk' => 'Москва в административных границах, включая ТиНАО и Зеленоград',
    'bangkok' => 'Пять исторических районов у реки, не весь Бангкок',
    'nyc' => NycSources.coverage,
    _ => coverage ?? '',
  };

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'lat': lat,
    'lon': lon,
    'zoom': zoom,
    'bounds': bounds,
    'footprints': footprints,
    if (coverage != null) 'coverage': coverage,
    if (coverageNote != null) 'coverage_note': coverageNote,
    if (snapshot != null) 'snapshot': snapshot!.toIso8601String(),
    if (buildingCount != null) 'building_count': buildingCount,
    if (researchEnabled != null) 'research_enabled': researchEnabled,
    if (buildingResearchEnabled != null)
      'building_research_enabled': buildingResearchEnabled,
    if (purposeSearchEnabled != null)
      'purpose_search_enabled': purposeSearchEnabled,
    if (photoSearchEnabled != null) 'photo_search_enabled': photoSearchEnabled,
    if (autoPhotoEnabled != null) 'auto_photo_enabled': autoPhotoEnabled,
    if (illustrationEnabled != null)
      'illustration_enabled': illustrationEnabled,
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
    'Подтверждённые факты и отдельно отмеченные сведения из результатов поиска.',
  ),
  expanded(
    'Расширенная',
    'Больше подходящих сведений из поиска Яндекса с пометкой ИИ; идентичность здания остаётся строгой.',
  );

  const ResearchAccuracy(this.title, this.description);
  final String title, description;
}

class CityCubit extends Cubit<City> {
  CityCubit([this._prefs, this.publicScope = false]) : super(City.spb) {
    try {
      _enabled = _prefs?.getBool(_enabledKey) ?? true;
      _metropolises = _prefs?.getBool(_metroKey) ?? true;
      _lastCore = _prefs?.getString(_coreKey) ?? 'spb';
      if (City.isMetropolis(_lastCore)) _lastCore = 'spb';
      _hiddenTreasures = !publicScope && (_prefs?.getBool(_treasuresKey) ?? false);
      _accuracy =
          ResearchAccuracy.values.asNameMap()[_prefs?.getString(
            _accuracyKey,
          )] ??
          ResearchAccuracy.balanced;
      _remembered = _prefs?.getString(_cityKey) ?? 'spb';
      if (_prefs?.getString(_coreKey) == null &&
          !City.isMetropolis(_remembered))
        _lastCore = _remembered;
      final raw = publicScope ? null : _prefs?.getString(_catalogKey);
      if (raw != null) {
        _cities = _parse(json.decode(raw));
        _hasCachedCatalogue = _cities.isNotEmpty;
        _available = _cities.any((city) => city.id != 'spb' || city.footprints);
      }
      if (_enabled) _emitCity(_selectedCity());
    } catch (_) {
      _cities = const [City.spb];
      _hasCachedCatalogue = false;
      _available = false;
    }
  }
  // Viewport/preferences are owner-scope state, never a static global.
  final _mapPositions = <String, ({double lat, double lon, double zoom})>{};
  String _mapFilter = 'all';
  ({double lat, double lon, double zoom})? mapPosition(String city) => _mapPositions[city];
  String mapFilter(String city) => state.id == city ? _mapFilter : 'all';
  void rememberMapPosition(String city, double lat, double lon, double zoom) {
    if (!_closing && !isClosed && state.id == city) _mapPositions[city] = (lat:lat,lon:lon,zoom:zoom);
  }
  void rememberMapFilter(String city, String value) {
    if (!_closing && !isClosed && state.id == city) _mapFilter = MapFilterSelection.fromStorage(value).storage;
  }
  void _emitCity(City next) {
    if (next.id != state.id) _mapFilter = 'all';
    emit(next);
  }
  static const _cityKey = 'location.city';
  static const _metroKey = 'location.metropolises';
  static const _coreKey = 'location.core_city';
  static const _catalogKey = 'location.cities';
  static const _enabledKey = 'location.enabled';
  static const _treasuresKey = 'location.hidden_treasures_beta';
  static const _accuracyKey = 'location.research_accuracy';
  final SharedPreferences? _prefs;
  final bool publicScope;
  List<City> _cities = const [City.spb];
  List<City> get cities => List.unmodifiable(
    _cities.where((city) => _metropolises || !city.metropolis),
  );
  bool _metropolises = true;
  bool get metropolises => _metropolises;
  bool get metropolitanAvailable => _cities.any((city) => city.metropolis);
  bool get hasNewYork => _cities.any((city) => city.id == 'nyc');
  String _lastCore = 'spb';
  City _selectedCity() {
    final visible = cities;
    return visible.where((it) => it.id == _remembered).firstOrNull ??
        visible.where((it) => it.id == _lastCore).firstOrNull ??
        visible.where((it) => it.id == 'spb').firstOrNull ??
        City.spb;
  }

  bool _available = false;
  bool _enabled = true;
  bool _hiddenTreasures = false;
  bool get hiddenTreasures => _hiddenTreasures;
  ResearchAccuracy _accuracy = ResearchAccuracy.balanced;
  ResearchAccuracy get accuracy => _accuracy;
  String _remembered = 'spb';
  bool get enabled => _enabled;
  bool get showControls =>
      _enabled &&
      _available &&
      !_awaitingInitialCatalogue &&
      cities.any((city) => city.id != 'spb' || city.footprints);
  bool get available => _available;
  Future<List<City>>? _refreshing;
  bool _closing = false;
  bool _hasCachedCatalogue = false;
  bool _awaitingInitialCatalogue = false;
  bool get awaitingInitialCatalogue => _enabled && _awaitingInitialCatalogue;
  Future<List<City>>? _startupCatalogue;
  Completer<http.Response?>? _refreshCancellation;
  Future<void>? _ownerCatalogueCleanup;

  /// Called once before mounting a freshly verified owner shell. A valid
  /// local catalogue needs no blocking network request; on cold start the
  /// shell shows a neutral catalogue loader instead of guessing a city.
  Future<List<City>> beginStartupRefresh() {
    if (!_enabled || _closing) return Future.value(cities);
    final cachedSelection = cities.any((city) => city.id == _remembered) ||
        (!_metropolises && City.isMetropolis(_remembered) &&
            cities.any((city) => city.id == _lastCore));
    _awaitingInitialCatalogue = !_hasCachedCatalogue || !cachedSelection;
    return _startupCatalogue = refresh();
  }

  /// The initial exact shared route joins this same authoritative read even
  /// if its own GET finishes just after the catalogue; a manual retry later
  /// can refresh again. No extra startup request or guessed city.
  Future<List<City>> catalogueForSharedLaunch() {
    final startup = _startupCatalogue;
    _startupCatalogue = null;
    return startup ?? refresh();
  }

  /// City metadata is backend data, not an unprotected UI preference.
  static Future<void> clearPersistedCatalogue() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_catalogKey);
    } catch (_) {}
  }

  List<HouseData>? samuiFeedCache;
  final _cityFeedCache = <String, List<HouseData>>{};
  final _cityFeaturedFeedCache = <String, Set<String>>{};

  List<HouseData>? feedCache(String city) =>
      city == 'samui' ? samuiFeedCache : _cityFeedCache[city];
  Set<String> featuredFeedCache(String city) =>
      _cityFeaturedFeedCache[city] ?? const {};
  void storeFeed(
    String city,
    List<HouseData> houses, {
    Set<String> featuredIds = const {},
  }) {
    if (_closing || isClosed) return;
    _cityFeaturedFeedCache[city] = Set.unmodifiable(featuredIds);
    if (city == 'samui')
      samuiFeedCache = List.unmodifiable(houses);
    else
      _cityFeedCache[city] = List.unmodifiable(houses);
  }

  // Only a newly observed committed fact revision can invalidate an exact
  // building marker; unrelated route returns must not refresh the map.
  final _committedBuildingFacts = StreamController<({String city, String id, String revision})>.broadcast();
  final _seenFactRevisions = <String>{};
  Stream<({String city, String id, String revision})> get committedBuildingFacts =>
      _committedBuildingFacts.stream;
  void notifyCommittedBuildingFacts(String city, String id, String revision) {
    if (isClosed || _closing || !_enabled || state.id != city || revision.isEmpty ||
        !_seenFactRevisions.add('$city/$id/$revision')) return;
    _committedBuildingFacts.add((city: city, id: id, revision: revision));
  }

  final _feedChanges = StreamController<void>.broadcast();
  Stream<void> get feedChanges => _feedChanges.stream;
  void notifyFeedChanged() {
    if (!isClosed && !_closing && _enabled && state.id != 'spb') _feedChanges.add(null);
  }

  @override
  Future<void> close() async {
    _closing = true;
    final cancel = _refreshCancellation;
    if (cancel != null && !cancel.isCompleted) cancel.complete(null);
    await _committedBuildingFacts.close();
    await _feedChanges.close();
    await super.close();
  }

  /// Invalidate immediately on revocation, before the old navigator's
  /// post-frame disposal. Persisted cleanup is initiated now and shared
  /// with the next owner scope, never delayed behind an old network read.
  Future<void> retireOwnerScope() {
    _closing = true;
    final cancel = _refreshCancellation;
    if (cancel != null && !cancel.isCompleted) cancel.complete(null);
    samuiFeedCache = null;
    _cityFeedCache.clear();
    _cityFeaturedFeedCache.clear();
    _mapPositions.clear();
    _mapFilter = 'all';
    _cities = const [City.spb];
    return _ownerCatalogueCleanup ??= publicScope ? Future<void>.value() : clearPersistedCatalogue();
  }

  Future<void> closeOwnerScope() async {
    final cleanup = retireOwnerScope();
    await close();
    await cleanup;
  }

  static Future<CityCubit> load({bool publicScope = false,
    Future<SharedPreferences> Function()? loadPreferences}) async {
    try {
      return CityCubit(await (loadPreferences ?? SharedPreferences.getInstance)(), publicScope);
    } catch (_) {
      return CityCubit(null, publicScope);
    }
  }

  static List<City> _parse(dynamic body) {
    final cities = <City>[];
    for (final item in body['cities'] as List) {
      try {
        final city = City.fromJson(item as Map<String, dynamic>);
        if (!CityIdentity.ids.contains(city.id) ||
            cities.any((c) => c.id == city.id))
          continue;
        if (city.metropolis && (!city.footprints || city.buildingCount == 0))
          continue;
        if (city.id == 'nyc' &&
            (city.snapshot == null || (city.buildingCount ?? 0) <= 0))
          continue;
        cities.add(city);
      } catch (_) {
        // A malformed optional city must not break the old catalog.
      }
    }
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

  Future<List<City>> refresh() => !_enabled || _closing
      ? Future.value(cities)
      : _refreshing ??= _request().whenComplete(() {
          _refreshing = null;
          _refreshCancellation = null;
          if (_awaitingInitialCatalogue && !_closing && !isClosed) {
            // A terminal network error or timeout also releases the neutral
            // first-load screen, falling back to the old safe catalogue.
            _awaitingInitialCatalogue = false;
            _emitCity(City.fromJson(state.toJson()));
          }
        });

  Future<List<City>> _request() async {
    try {
      final previousCatalogue = json.encode(_cities.map((it) => it.toJson()).toList());
      final previousAvailable = _available;
      final cancel = _refreshCancellation = Completer<http.Response?>();
      final res = await Future.any<http.Response?>([
        http.get(Uri.parse('${HouseRepository.baseUrl}/v1/cities')),
        cancel.future,
      ]).timeout(const Duration(seconds: 5));
      if (_closing || res == null) return cities;
      if (res.statusCode == 404) {
        _available = false;
        _cities = const [City.spb];
      } else if (res.statusCode == 200) {
        final found = _parse(json.decode(utf8.decode(res.bodyBytes)));
        if (found.isNotEmpty) {
          _available = true;
          _cities = found;
        } else {
          _available = false;
          _cities = const [City.spb];
        }
      } else {
        return cities;
      }
      final next = _enabled ? _selectedCity() : City.spb;
      final changed = previousAvailable != _available ||
          previousCatalogue != json.encode(_cities.map((it) => it.toJson()).toList()) ||
          json.encode(state.toJson()) != json.encode(next.toJson());
      final wasAwaiting = _awaitingInitialCatalogue;
      _awaitingInitialCatalogue = false;
      _hasCachedCatalogue = true;
      if (!isClosed && (changed || wasAwaiting)) _emitCity(City.fromJson(next.toJson()));
      try {
        if (_closing || publicScope) return cities;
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
    if (_enabled == enabled || _closing || isClosed) return;
    _enabled = enabled;
    if (!enabled) _mapFilter = 'all';
    final selected = _selectedCity();
    _emitCity(City.fromJson((enabled ? selected : City.spb).toJson()));
    try {
      await _prefs?.setBool(_enabledKey, enabled);
    } catch (_) {}
    if (enabled) await refresh();
  }

  Future<void> setMetropolises(bool enabled) async {
    if (_metropolises == enabled || _closing || isClosed) return;
    _metropolises = enabled;
    _emitCity(City.fromJson((_enabled ? _selectedCity() : City.spb).toJson()));
    try {
      await _prefs?.setBool(_metroKey, enabled);
    } catch (_) {}
    if (enabled && _enabled) await refresh();
  }

  Future<void> setHiddenTreasures(bool enabled) async {
    if (publicScope || _hiddenTreasures == enabled || _closing || isClosed) return;
    _hiddenTreasures = enabled;
    // Preserve selected city; changing this independent preference cannot
    // start research or switch the old city/map mode on.
    _emitCity(City.fromJson(state.toJson()));
    try {
      await _prefs?.setBool(_treasuresKey, enabled);
    } catch (_) {}
  }

  Future<void> setResearchAccuracy(ResearchAccuracy accuracy) async {
    if (_accuracy == accuracy || _closing || isClosed) return;
    _accuracy = accuracy;
    _emitCity(City.fromJson(state.toJson()));
    try {
      await _prefs?.setString(_accuracyKey, accuracy.name);
    } catch (_) {}
  }

  Future<void> choose(City city) async {
    final selected = cities.where((it) => it.id == city.id).firstOrNull;
    if (!_enabled || selected == null || _closing || isClosed) return;
    if (!state.metropolis) _lastCore = state.id;
    _remembered = selected.id;
    if (!selected.metropolis) _lastCore = selected.id;
    _emitCity(selected);
    try {
      await _prefs?.setString(_cityKey, selected.id);
      await _prefs?.setString(_coreKey, _lastCore);
    } catch (_) {}
  }
}
