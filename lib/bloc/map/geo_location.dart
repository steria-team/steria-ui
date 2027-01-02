import 'package:latlong2/latlong.dart';

import '../city/city.dart';
import 'geo_location_types.dart';

export 'geo_location_stub.dart'
    if (dart.library.js_interop) 'geo_location_web.dart'
    show locateOnce;
export 'geo_location_types.dart';

City? cityForFix(GeoFix fix, Iterable<City> cities) {
  if (!fix.isValid) return null;
  City? match;
  for (final city in cities) {
    if (!_contains(city.bounds, fix.point)) continue;
    if (match != null) return null;
    match = city;
  }
  return match;
}

bool _contains(List<double> bounds, LatLng point) {
  if (bounds case [final west, final south, final east, final north]) {
    if (!(west >= -180 && west < east && east <= 180)) return false;
    if (!(south >= -85 && south < north && north <= 85)) return false;
    return west <= point.longitude &&
        point.longitude <= east &&
        south <= point.latitude &&
        point.latitude <= north;
  }
  return false;
}
