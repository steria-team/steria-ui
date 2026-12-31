import 'package:steriaf/bloc/city/city_identity.dart';

import 'house_data.dart';

/// Stable, public, city-scoped card identity. No address, credentials,
/// geolocation, search terms or route/session state are encoded in a link.
class BuildingShareTarget {
  const BuildingShareTarget._(this.city, this.id);

  final String city, id;

  static BuildingShareTarget? exact(String city, String id) {
    if (id.length > 64) return null;
    final valid = city == 'spb'
        ? RegExp(r'^[0-9a-f]{16}$').hasMatch(id)
        : CityIdentity.isExactFeature(city, id) &&
              RegExp(r'-[1-9][0-9]*$').hasMatch(id);
    return valid ? BuildingShareTarget._(city, id) : null;
  }

  static BuildingShareTarget? forHouse(HouseData house) {
    if (house.cityId == 'spb' && house.legacyIdentityAmbiguous) return null;
    final id = house.cityId == 'spb' ? house.legacyId : house.featureId;
    return id == null ? null : exact(house.cityId, id);
  }

  /// OAuth returns are handled by their existing separate path.
  static bool isIncoming(Uri address) =>
      address.queryParametersAll.containsKey('building') &&
      !address.queryParametersAll.containsKey('signin') &&
      !address.queryParametersAll.containsKey('signin_error');

  static BuildingShareTarget? parse(Uri address) {
    if (!isIncoming(address) || address.userInfo.isNotEmpty) return null;
    final q = address.queryParametersAll;
    if (q.length != 2 || q['city']?.length != 1 || q['building']?.length != 1) {
      return null;
    }
    return exact(q['city']!.single, q['building']!.single);
  }

  /// The web base path is important for GitHub Pages. Strip everything in
  /// the current address except the app origin/path and the exact public ID.
  Uri link(Uri appBase) => Uri(
    scheme: appBase.scheme,
    host: appBase.host,
    port: appBase.hasPort ? appBase.port : null,
    path: appBase.path,
    queryParameters: {'city': city, 'building': id},
  );

  bool matches(HouseData house) =>
      house.cityId == city &&
      (city != 'spb' || !house.legacyIdentityAmbiguous) &&
      (city == 'spb' ? house.legacyId : house.featureId) == id;
}

/// Coordinates already supplied for the selected physical building. No
/// nearest result, address geocoding or live visitor location is requested.
Uri? buildingDirections(HouseData house) {
  // The known-point museum complex is not evidence for the separate
  // Kshesinskaya mansion. Keep its map point, but never route to an
  // adjacent/ambiguous physical building as if it were an exact target.
  if (house.cityId == 'spb' && house.legacyIdentityAmbiguous) return null;
  final lat = house.lat, lon = house.lon;
  if (lat == null ||
      lon == null ||
      !lat.isFinite ||
      !lon.isFinite ||
      lat < -90 ||
      lat > 90 ||
      lon < -180 ||
      lon > 180 ||
      (lat == 0 && lon == 0))
    return null;
  return Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'destination': '$lat,$lon',
  });
}
