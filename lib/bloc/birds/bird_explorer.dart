import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';

import 'birds.dart';

String? birdProvince(String city) => switch (city) {
  'samui' => 'TH-84',
  'bangkok' => 'TH-10',
  _ => null,
};

enum BirdOrder {
  frequency('Часто встречаются'),
  recent('Недавно видели'),
  name('По алфавиту'),
  family('По семейству');

  const BirdOrder(this.label);
  final String label;
}

int birdAge(DateTime? date, DateTime now) {
  if (date == null) return 99999;
  DateTime midnight(DateTime value) =>
      DateTime.utc(value.year, value.month, value.day);
  return midnight(now).difference(midnight(date)).inDays;
}

String birdSeen(DateTime? value, DateTime now, {bool stamp = false}) {
  if (value == null) return 'Давно';
  final age = birdAge(value, now);
  if (!stamp && age > 30) return 'Давно';
  const months = [
    'янв.',
    'февр.',
    'мар.',
    'апр.',
    'мая',
    'июн.',
    'июл.',
    'авг.',
    'сент.',
    'окт.',
    'нояб.',
    'дек.',
  ];
  final day = switch (age) {
    0 => 'Сегодня',
    1 => 'Вчера',
    _ => '${value.day} ${months[value.month - 1]}',
  };
  if (!stamp && (age != 0 || value.hour == 0 && value.minute == 0)) return day;
  return '$day, ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
}

String speciesCount(int n) {
  if (n % 100 >= 11 && n % 100 <= 14) return '$n видов';
  return switch (n % 10) {
    1 => '$n вид',
    >= 2 && <= 4 => '$n вида',
    _ => '$n видов',
  };
}

/// A single owner + city lifetime. The province shown in the catalogue never
/// changes the city or camera. A late reply can only populate its own key.
class BirdExplorer extends ChangeNotifier {
  BirdExplorer(
    this.api,
    this.province, {
    this.cityName,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  // Species responses include newly synced media, latest encounters and
  // frequency as well as slower taxonomic data. Refresh the visible response
  // at the observation interval; the server still reuses signed media URLs.
  static const _observationsLifetime = Duration(minutes: 30);
  static const _placesLifetime = Duration(days: 1);
  final DateTime Function() _clock;
  final Map<String, DateTime> _fetchedAt = {};
  final Map<String, DateTime> _inFlight = {};

  bool _fresh(DateTime? started, Duration lifetime) {
    if (started == null) return false;
    final age = _clock().difference(started);
    return !age.isNegative && age < lifetime;
  }

  // A suspended PWA may deliver callbacks even after an entire cache lifetime.
  // A second request supersedes such a callback, including its error/finally.
  DateTime? _begin(String key, Duration lifetime, {bool retry = false}) {
    if (_disposed ||
        _fresh(_inFlight[key], lifetime) ||
        !retry && _fresh(_fetchedAt[key], lifetime))
      return null;
    final started = _clock();
    _inFlight[key] = started;
    _busy.add(key);
    _failed.remove(key);
    notifyListeners();
    return started;
  }

  void _finish(String key, DateTime started) {
    if (_disposed || _inFlight[key] != started) return;
    _inFlight.remove(key);
    _busy.remove(key);
    notifyListeners();
  }

  final BirdApi api;
  final String province;
  final String? cityName;
  bool _disposed = false;
  final Map<String, BirdData> _data = {};
  final Set<String> _busy = {}, _failed = {};
  List<BirdRegion> regions = const [];
  String? region;
  String query = '';
  bool audioOnly = false, notable = false, labels = true;
  MapHomeMarkers markers = MapHomeMarkers.illustrations;
  BirdOrder order = BirdOrder.recent;
  LatLng? origin;
  int radius = 5;
  bool locationFailed = false;
  bool manual = false;
  int _nearEpoch = 0;
  BirdData? _near;
  String? _nearKey;
  bool get locating => _busy.contains('location');
  bool get nearbyPending => locating || _busy.contains('nearby');
  bool get nearbyFailed => _failed.contains('nearby');
  List<BirdPlace> get nearby => _near?.hotspots ?? const [];
  String get _region => region ?? province;
  String _obs(String code) => notable ? 'notable:$code' : 'obs:$code';
  String get regionName => region == null
      ? 'Область карты'
      : region == 'TH'
      ? 'Весь Таиланд'
      : regions.where((r) => r.code == region).firstOrNull?.name ?? _region;
  List<BirdSpecies> get local => _data[province]?.species ?? const [];
  List<BirdObservation> get observations =>
      _data[_obs(province)]?.observations ?? const [];
  List<BirdPlace> get places => _data['places']?.hotspots ?? const [];
  bool get filtered =>
      audioOnly ||
      notable ||
      !labels ||
      markers != MapHomeMarkers.illustrations;
  bool get choosingRegions => _busy.contains('regions');
  bool get regionsFailed => _failed.contains('regions');
  Iterable<String> _keys({
    bool national = false,
    bool catalogue = false,
  }) sync* {
    if (!catalogue || region == null) {
      yield province;
      yield _obs(province);
      yield 'places';
    } else {
      yield _region;
      if (notable) yield _obs(_region);
    }
    if (national) {
      yield 'TH';
      if (notable) yield _obs('TH');
    }
  }

  bool loading({bool national = false, bool catalogue = false}) =>
      _keys(national: national, catalogue: catalogue).any(_busy.contains);
  bool failed({bool national = false, bool catalogue = false}) =>
      _keys(national: national, catalogue: catalogue).any(_failed.contains);
  BirdData? stale({
    bool national = false,
    bool catalogue = false,
    bool nearby = false,
  }) {
    if (nearby) return _near?.stale == true || nearbyFailed ? _near : null;
    for (final key in _keys(national: national, catalogue: catalogue)) {
      final cached = _data[key];
      if (cached != null && (cached.stale || _failed.contains(key)))
        return cached;
    }
    return null;
  }

  void change(VoidCallback update) {
    if (_disposed) return;
    update();
    notifyListeners();
  }

  Future<void> _read(
    String key,
    Future<BirdData> Function() request, {
    bool retry = false,
    Duration lifetime = _observationsLifetime,
  }) async {
    final started = _begin(key, lifetime, retry: retry);
    if (started == null) return;
    try {
      final result = await request();
      if (_disposed || _inFlight[key] != started) return;
      _data[key] = result;
      _fetchedAt[key] = started;
      // Bound memory while browsing many provinces. Keep the map and the
      // active catalogue even when replies complete in a different order.
      final keep = {
        province,
        'places',
        'TH',
        _region,
        _obs(province),
        _obs(_region),
        _obs('TH'),
      };
      while (_data.length > 12) {
        final oldest = _data.keys.firstWhere((k) => !keep.contains(k));
        _data.remove(oldest);
        _fetchedAt.remove(oldest);
        _failed.remove(oldest);
      }
    } catch (_) {
      if (!_disposed && _inFlight[key] == started) _failed.add(key);
    } finally {
      _finish(key, started);
    }
  }

  void loadMap({bool retry = false}) {
    _read(province, () => api.species(province), retry: retry);
    _read(
      'places',
      () => api.hotspots(province),
      retry: retry,
      lifetime: _placesLifetime,
    );
    _loadObservations(province, retry: retry);
  }

  void _loadObservations(String code, {bool retry = false}) {
    final flag = notable;
    _read(
      _obs(code),
      () => api.observations(code, notable: flag),
      retry: retry,
      lifetime: _observationsLifetime,
    );
  }

  void loadCatalogue(String code, {bool retry = false}) {
    _read(code, () => api.species(code), retry: retry);
    if (notable) _loadObservations(code, retry: retry);
  }

  /// Explicit retry bypasses freshness only for the affected sources.
  void retryVisible({bool catalogue = false, bool national = false}) {
    for (final key in _keys(catalogue: catalogue, national: national)) {
      if (_failed.contains(key) || _data[key]?.stale == true)
        _fetchedAt.remove(key);
    }
    if (catalogue && region != null) {
      loadCatalogue(_region);
    } else {
      loadMap();
    }
    if (national) loadCatalogue('TH');
  }

  void setNotable(bool value) {
    change(() => notable = value);
    _loadObservations(province);
    if (region != null) loadCatalogue(_region);
  }

  Future<void> loadRegions() async {
    const key = 'regions';
    final started = _begin(key, _placesLifetime);
    if (started == null) return;
    try {
      final rows = await api.regions();
      if (!_disposed && _inFlight[key] == started) {
        regions = rows;
        _fetchedAt[key] = started;
      }
    } catch (_) {
      if (!_disposed && _inFlight[key] == started) _failed.add(key);
    } finally {
      _finish(key, started);
    }
  }

  void selectRegion(String? code) {
    change(() => region = code);
    if (code != null) loadCatalogue(code);
  }

  /// A visible nearby list can refresh its contents from the original
  /// centre. This path never prompts for a position or moves the camera.
  bool refreshNearby({bool retry = false}) {
    final point = origin;
    if (_disposed ||
        point == null ||
        locating ||
        _fresh(_inFlight['nearby'], _placesLifetime) ||
        !retry &&
            !nearbyPending &&
            (_near == null || _fresh(_fetchedAt['nearby'], _placesLifetime)))
      return false;
    unawaited(around(point, radius, fromMap: manual));
    return true;
  }

  void cancelNearby() {
    _nearEpoch++;
    _inFlight.remove('nearby');
    _busy.removeAll(['location', 'nearby']);
  }

  void locationError() {
    cancelNearby();
    change(() {
      _failed.remove('nearby');
      _near = null;
      origin = null;
      manual = false;
      locationFailed = true;
    });
  }

  Future<void> locate(Future<LatLng> Function() locate) async {
    cancelNearby();
    final token = _nearEpoch;
    change(() {
      _busy.add('location');
      _failed.remove('nearby');
      manual = false;
      locationFailed = false;
      origin = null;
      _near = null;
    });
    try {
      final result = await locate();
      if (_disposed || token != _nearEpoch) return;
      _busy.remove('location');
      await around(result, radius);
    } catch (_) {
      if (_disposed || token != _nearEpoch) return;
      locationError();
    }
  }

  Future<void> around(
    LatLng point,
    int distance, {
    bool fromMap = false,
  }) async {
    cancelNearby();
    final token = _nearEpoch;
    final started = _clock();
    _inFlight['nearby'] = started;
    final key = '${point.latitude}:${point.longitude}:$distance';
    change(() {
      _busy.add('nearby');
      _failed.remove('nearby');
      locationFailed = false;
      manual = fromMap;
      radius = distance;
      origin = point;
      if (_nearKey != key) _near = null;
      _nearKey = key;
    });
    try {
      final result = await api.nearby(
        point.latitude,
        point.longitude,
        distance,
      );
      if (_disposed || token != _nearEpoch) return;
      _fetchedAt['nearby'] = started;
      _near = BirdData(
        hotspots:
            result.hotspots
                .where((p) => p.distanceKm <= distance && p.distanceKm >= 0)
                .toList()
              ..sort((a, b) => a.distanceKm.compareTo(b.distanceKm)),
        updatedAt: result.updatedAt,
        stale: result.stale,
      );
    } catch (_) {
      if (token == _nearEpoch) _failed.add('nearby');
    } finally {
      if (!_disposed && token == _nearEpoch) _finish('nearby', started);
    }
  }

  List<BirdObservation> recent(DateTime now) => [
    for (final o in observations)
      if ((!notable || o.notable) &&
          birdAge(o.observedAt, now) >= 0 &&
          birdAge(o.observedAt, now) < 14)
        o,
  ];

  List<BirdSpecies> matching(String code) {
    final notableCodes = notable
        ? _data[_obs(code)]?.observations
                  .where((o) => o.notable)
                  .map((o) => o.code)
                  .toSet() ??
              <String>{}
        : null;
    final results = [
      for (final bird in _data[code]?.species ?? const <BirdSpecies>[])
        if ((!audioOnly || bird.hasAudio) &&
            (notableCodes == null || notableCodes.contains(bird.code)) &&
            bird.matches(query))
          bird,
    ];
    results.sort((a, b) {
      final comparison = switch (order) {
        BirdOrder.frequency => b.frequency.compareTo(a.frequency),
        BirdOrder.recent => (b.lastSeen?.millisecondsSinceEpoch ?? 0).compareTo(
          a.lastSeen?.millisecondsSinceEpoch ?? 0,
        ),
        BirdOrder.family => a.family.compareTo(b.family),
        BirdOrder.name => 0,
      };
      return comparison == 0
          ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
          : comparison;
    });
    return results;
  }

  List<BirdSpecies> onMap(LatLngBounds bounds, DateTime now) {
    final codes = {
      for (final o in recent(now))
        if (bounds.contains(LatLng(o.lat, o.lng))) o.code,
      if (!notable)
        for (final p in places)
          if (bounds.contains(LatLng(p.lat, p.lng))) p.topSpecies,
    };
    return matching(province).where((s) => codes.contains(s.code)).toList();
  }

  @override
  void dispose() {
    _disposed = true;
    cancelNearby();
    super.dispose();
  }
}
