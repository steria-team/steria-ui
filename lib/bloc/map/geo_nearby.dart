import 'dart:math' as math;

import 'package:latlong2/latlong.dart';
import 'package:steriaf/api/owner_http.dart' as http;
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/city/city_identity.dart';
import 'package:steriaf/bloc/house/building_share_target.dart';
import 'package:steriaf/bloc/map/city_features.dart';

class NearbyResult {
  const NearbyResult({required this.entries, required this.partial});

  final List<NearbyEntry> entries;

  final bool partial;
}

class NearbyEntry {
  const NearbyEntry({required this.feature, required this.meters});

  final CityFeature feature;

  final int meters;
}

typedef _ReadKey = (http.OwnerAccessTransport?, int?, String, MapArea);
final _pending = Expando<Map<_ReadKey, Future<FeaturePage>>>();

Future<NearbyResult> loadNearby(
  CityFeatureRepository repository,
  City city,
  LatLng point,
  int radius, {
  bool Function()? isCurrent,
}) async {
  if (!const {250, 500, 1000, 2000}.contains(radius)) {
    throw ArgumentError.value(radius, 'radius');
  }
  final bounds = city.bounds;
  if (!CityIdentity.ids.contains(city.id) ||
      !point.isValid ||
      bounds.length != 4 ||
      !(bounds[0] >= -180 &&
          bounds[0] < bounds[2] &&
          bounds[2] <= 180 &&
          bounds[1] >= -85 &&
          bounds[1] < bounds[3] &&
          bounds[3] <= 85 &&
          point.longitude >= bounds[0] &&
          point.longitude <= bounds[2] &&
          point.latitude >= bounds[1] &&
          point.latitude <= bounds[3])) {
    throw ArgumentError('Expected a valid point in the selected city');
  }

  final transport = http.OwnerAccessTransport.active;
  final epoch = http.accessEpoch;
  void checkAccess() {
    if (isCurrent?.call() == false ||
        transport != http.OwnerAccessTransport.active ||
        !http.accessEpochIsCurrent(epoch)) {
      throw StateError('Map access changed');
    }
  }

  Future<FeaturePage> read(MapArea area) {
    final key = (transport, epoch, city.id, area);
    final pending = _pending[repository] ??= {};
    return pending.putIfAbsent(key, () {
      return repository
          .features(city.id, [area.west, area.south, area.east, area.north], 15)
          .whenComplete(() {
            pending.remove(key);
          });
    });
  }

  checkAccess();
  final area = _viewport(point, radius);
  final page = await read(area);
  checkAccess();
  final crowded = page.truncated || page.features.length >= 500;
  final features = <CityFeature>[...page.features];
  if (crowded && features.isNotEmpty) {
    try {
      final center = await read(_viewport(point, 150));
      features.addAll(center.features);
    } catch (_) {}
    checkAccess();
  }

  final dy = radius / 110000;
  final dx = dy / math.cos(point.latitudeInRad);
  var partial =
      crowded ||
      page.hasSkippedFeatures ||
      point.longitude - dx < math.max(bounds[0], area.west) ||
      point.longitude + dx > math.min(bounds[2], area.east) ||
      point.latitude - dy < bounds[1] ||
      point.latitude + dy > bounds[3];
  final found = <String, (CityFeature, double)>{};
  for (final feature in features) {
    if (!_exact(city.id, feature.id)) {
      partial = true;
      continue;
    }
    if (found.containsKey(feature.id)) continue;
    final meters = _distance(point, feature);
    if (!meters.isFinite) {
      partial = true;
    } else if (meters <= radius + _boundaryTolerance) {
      found[feature.id] = (feature, meters);
    }
  }
  final sorted = found.values.toList()
    ..sort((a, b) {
      final byDistance = a.$2.compareTo(b.$2);
      return byDistance != 0 ? byDistance : a.$1.id.compareTo(b.$1.id);
    });
  return NearbyResult(
    entries: List.unmodifiable(
      sorted.map(
        (item) => NearbyEntry(feature: item.$1, meters: item.$2.round()),
      ),
    ),
    partial: partial,
  );
}

final _petersburg = RegExp(
  r'^spb-(osm-(way|relation)-[1-9][0-9]*|legacy-[0-9a-f]{16})$',
);
bool _exact(String city, String id) => city == 'spb'
    ? _petersburg.hasMatch(id)
    : BuildingShareTarget.exact(city, id) != null;

MapArea _viewport(LatLng point, int radius) {
  final y = (point.latitude * 500).round() * 2;
  final x = (point.longitude * 250).round() * 4;
  final dy = (radius / 110).ceil() + 1;
  final cosLat = math.cos((y.abs() + dy) * math.pi / 180000);
  final dx = math.min(50, (radius / (110 * cosLat)).ceil() + 2);
  return (
    west: math.max(-180.0, (x - dx) / 1000),
    south: (y - dy) / 1000,
    east: math.min(180.0, (x + dx) / 1000),
    north: (y + dy) / 1000,
  );
}

const _meters = Distance(roundResult: false);
const _boundaryTolerance = .001;

double _distance(LatLng origin, CityFeature feature) {
  if (feature.point case final point?) {
    return point.isValid ? _meters(origin, point) : double.nan;
  }

  final scale = math.cos(origin.latitudeInRad);
  var best = double.infinity;
  late LatLng nearest;
  for (final part in feature.rings) {
    if (part.isEmpty) return double.nan;
    var inside = false;
    for (final ring in part) {
      if (ring.length < 4 || ring.first != ring.last) return double.nan;
      var a = ring.first;
      for (final b in ring.skip(1)) {
        if (!b.isValid) return double.nan;
        final x = (a.longitude - origin.longitude) * scale;
        final y = a.latitude - origin.latitude;
        final dx = (b.longitude - a.longitude) * scale;
        final dy = b.latitude - a.latitude;
        if ((a.latitude > origin.latitude) != (b.latitude > origin.latitude) &&
            x - y * dx / dy > 0) {
          inside = !inside;
        }
        final length2 = dx * dx + dy * dy;
        final t = length2 == 0
            ? 0.0
            : (-(x * dx + y * dy) / length2).clamp(0.0, 1.0);
        final px = x + t * dx, py = y + t * dy;
        final d2 = px * px + py * py;
        if (d2 < best) {
          best = d2;
          nearest = LatLng(origin.latitude + py, origin.longitude + px / scale);
        }
        a = b;
      }
    }
    if (inside) return 0;
  }
  return best.isFinite ? _meters(origin, nearest) : double.nan;
}
