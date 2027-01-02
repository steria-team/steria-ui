import 'package:steriaf/bloc/house/house_data.dart';
import 'package:steriaf/data/featured_houses.dart';

import 'map_home_art.dart';

/// Local display metadata only. Keys refer to the individual footprints in
/// the city packs. Never join by title, address or distance, even inside a
/// large complex. The selected feature remains the map's original object.
typedef MapHomeLandmark = ({String title, MapHomeArt art, HousePhoto? photo});

final _assets = {
  for (final house in featuredHouses)
    if (house.photo?.asset case final asset?) asset: house,
};

MapHomeLandmark? mapHomeLandmark(String city, String id) {
  if (!id.startsWith('$city-')) return null;
  if (_bundled[id] case final entry?) {
    final house = _assets['lib/data/photos/${entry.$1}.jpg']!;
    return (title: house.name, art: entry.$2, photo: house.photo);
  }
  final item = _known[id];
  return item == null ? null : (title: item.$1, art: item.$2, photo: null);
}

// steria/map-data/spb.geojson.gz (OSM 2026-12-29, SHA-256 819c2efb…).
// Verified against the named/addressed footprint and the corresponding
// featuredHouses entry. The mosque and palace complex have no safe match.
const _bundled = {
  'spb-osm-relation-3229838': ('saint_isaac', MapHomeArt.dome),
  'spb-osm-way-102305449': ('singer_house', MapHomeArt.spire),
  'spb-osm-relation-3296328': ('kunstkamera', MapHomeArt.spire),
  'spb-osm-way-28966446': ('savior_on_blood', MapHomeArt.cathedral),
  'spb-osm-relation-16655507': ('eliseevsky', MapHomeArt.house),
  'spb-osm-relation-238571': ('mikhailovsky_castle', MapHomeArt.palace),
  'spb-osm-way-43679385': ('kschessinska_mansion', MapHomeArt.house),
  'spb-osm-relation-2864743': ('smolny_cathedral', MapHomeArt.cathedral),
  'spb-osm-relation-11763697': ('kazan_cathedral', MapHomeArt.dome),
  'spb-osm-way-23688060': ('buddhist_temple', MapHomeArt.temple),
  'spb-osm-way-49832671': ('au_pont_rouge', MapHomeArt.spire),
  'spb-osm-relation-1690283': ('mariinsky_theatre', MapHomeArt.theatre),
  'spb-osm-relation-5933725': ('house_of_soviets', MapHomeArt.theatre),
  'spb-osm-way-870663628': ('chesme_church', MapHomeArt.cathedral),
  'spb-osm-relation-3107676': ('astoria', MapHomeArt.house),
  'spb-osm-relation-1588865': ('beloselsky_palace', MapHomeArt.palace),
  'spb-osm-relation-3084726': ('exchange', MapHomeArt.theatre),
  'spb-osm-relation-1502547': ('mikhailovsky_palace', MapHomeArt.palace),
  'spb-osm-way-305677141': ('lakhta_center', MapHomeArt.tower),
};
// Other footprints from the same SPb extract and map-data/{city}.pack.tar.gz
// for msk (aa90d2ac…), bangkok (3f84e42f…) and NYC OTI (992fd915…).
const _known = {
  'spb-osm-relation-2612859': ('Адмиралтейство', MapHomeArt.spire),
  'spb-osm-relation-1084724': ('Эрмитажный театр', MapHomeArt.theatre),
  'spb-osm-relation-1453436': ('Главный штаб', MapHomeArt.palace),
  'msk-osm-relation-225033': ('Большой Кремлёвский дворец', MapHomeArt.palace),
  'msk-osm-relation-3030568': (
    'Собор Василия Блаженного',
    MapHomeArt.cathedral,
  ),
  'msk-osm-relation-3334755': ('Большой театр', MapHomeArt.theatre),
  'nyc-oti-778052': ('Empire State Building', MapHomeArt.tower),
  'nyc-oti-507159': ('Flatiron Building', MapHomeArt.tower),
  'nyc-oti-556382': ('New York Public Library', MapHomeArt.theatre),
  'nyc-oti-464793': ('Chrysler Building', MapHomeArt.tower),
  'bangkok-osm-way-23482275': ('Ват Арун', MapHomeArt.temple),
};
