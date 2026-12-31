/// Stable city and building identities advertised by the server. OSM
/// and NYC OTI IDs are different namespaces; never substitute one for another.
class CityIdentity {
  static const ids = {'spb', 'samui', 'msk', 'bangkok', 'nyc'};
  static const importedCities = {'msk', 'bangkok', 'nyc'};
  static const featureCities = {'samui', ...importedCities};

  static bool isExactFeature(String city, Object? id) {
    if (id is! String || !featureCities.contains(city)) return false;
    return (city == 'nyc'
            ? RegExp(r'^nyc-oti-[1-9][0-9]*$')
            : RegExp('^$city-osm-(way|relation)-[0-9]+\$'))
        .hasMatch(id);
  }

  // Keep older server compatibility for established cities, but an NYC
  // contour can be opened only with an exact OTI ID, not a synthetic OSM ID.
  static bool acceptsFeature(String city, Object? id) =>
      id is String &&
      id.isNotEmpty &&
      (city != 'nyc' || isExactFeature(city, id));
}

/// NYC contours use municipal data, not OSM. The base map tiles are still
/// credited to OpenStreetMap separately wherever displayed.
class NycSources {
  static const credit = 'NYC Open Data · OTI / LPC';
  static const coverage = 'Манхэттен (не весь Нью-Йорк)';
  static const scope =
      'Исторические сведения о памятниках и зданиях исторических районов; не обо всех зданиях.';
  static final footprints = Uri.parse(
    'https://data.cityofnewyork.us/d/5zhs-2jue',
  );
  static final addressPoints = Uri.parse(
    'https://data.cityofnewyork.us/d/uf93-f8nk',
  );
  static final landmarks = Uri.parse(
    'https://data.cityofnewyork.us/d/gpmc-yuvp',
  );
  static final terms = Uri.parse(
    'https://data.cityofnewyork.us/stories/s/Terms-of-Use/k9k7-3cje/',
  );
}
