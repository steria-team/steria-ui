import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/map/geo_location.dart';
import 'package:steriaf/bloc/map/geo_nearby.dart';

enum GeoPanel {
  idle,
  locating,
  denied,
  help,
  unavailable,
  timeout,
  unsupported,
  outside,
  confirm,
  approximate,
  manual,
  loading,
  results,
  failed,
}

class MapGeoController extends ChangeNotifier {
  MapGeoController(
    this.cities,
    this.switchCity, {
    this.locate = locateOnce,
    this.nearby = loadNearby,
  }) : _city = cities.state.id;

  final CityCubit cities;
  final ValueChanged<City> switchCity;
  final Future<GeoFix> Function() locate;
  final Future<NearbyResult> Function(
    CityFeatureRepository,
    City,
    LatLng,
    int, {
    bool Function()? isCurrent,
  })
  nearby;
  final _repository = CityFeatureRepository();
  String _city;
  int _request = 0;
  bool _search = false;
  GeoPanel panel = GeoPanel.idle;
  GeoFix? _candidate;
  City? destination;
  GeoFix? fix;
  bool manual = false;
  int radius = 1000;
  NearbyResult? result;
  bool get open => panel != GeoPanel.idle;
  bool get picking => panel == GeoPanel.manual;

  void _show(GeoPanel value) {
    panel = value;
    notifyListeners();
  }

  bool _current(int token) =>
      token == _request &&
      !cities.isClosed &&
      cities.enabled &&
      cities.state.id == _city;

  void syncCity(String city) {
    if (_city == city) return;
    _city = city;
    _clear();
    panel = GeoPanel.idle;
    fix = null;
  }

  void _clear() {
    _request++;
    destination = null;
    _candidate = null;
    result = null;
  }

  void close({bool forget = false}) {
    _clear();
    if (forget) fix = null;
    _show(GeoPanel.idle);
  }

  Future<void> start({bool search = false}) async {
    if (panel == GeoPanel.locating || cities.state.id != _city) return;
    _clear();
    final token = _request;
    fix = null;
    _search = search;
    radius = 1000;
    _show(GeoPanel.locating);
    late final GeoFix value;
    try {
      value = await locate();
    } catch (error) {
      if (_current(token)) {
        _show(switch (error) {
          GeoFailure.denied => GeoPanel.denied,
          GeoFailure.unsupported => GeoPanel.unsupported,
          GeoFailure.timeout => GeoPanel.timeout,
          _ => GeoPanel.unavailable,
        });
      }
      return;
    }
    if (!_current(token)) return;
    final city = cityForFix(value, cities.cities);
    if (city == null) {
      _show(GeoPanel.outside);
    } else if (city.id != _city) {
      _candidate = value;
      destination = city;
      _show(GeoPanel.confirm);
    } else {
      _apply(value);
    }
  }

  void confirm() {
    final candidate = _candidate;
    if (candidate == null || panel != GeoPanel.confirm) return;
    final city = cityForFix(candidate, cities.cities);
    if (city == null ||
        city.id != destination?.id ||
        cities.state.id != _city) {
      _show(GeoPanel.outside);
      return;
    }
    switchCity(city);
    if (cities.state.id != city.id) {
      close();
      return;
    }
    _city = city.id;
    _apply(candidate);
  }

  void _apply(GeoFix value, {bool picked = false}) {
    _clear();
    fix = value;
    manual = picked;
    if (value.accuracy > 100) {
      _show(GeoPanel.approximate);
    } else if (_search || picked) {
      load(radius);
    } else {
      _show(GeoPanel.idle);
    }
  }

  void help() => _show(GeoPanel.help);
  void retry() => start(search: _search);
  void pick() => _show(GeoPanel.manual);

  void usePoint(LatLng point) {
    final value = GeoFix(point, 0);
    if (cityForFix(value, [cities.state]) == null) {
      _show(GeoPanel.outside);
      return;
    }
    _apply(value, picked: true);
  }

  Future<void> load(int meters) async {
    final origin = fix;
    if (origin == null || (panel == GeoPanel.loading && meters == radius))
      return;
    final token = ++_request;
    result = null;
    radius = meters;
    _show(GeoPanel.loading);
    try {
      final data = await nearby(
        _repository,
        cities.state,
        origin.point,
        meters,
        isCurrent: () => _current(token),
      );
      if (!_current(token)) return;
      result = data;
      _show(GeoPanel.results);
    } catch (_) {
      if (_current(token)) _show(GeoPanel.failed);
    }
  }

  @override
  void dispose() {
    _request++;
    super.dispose();
  }
}
