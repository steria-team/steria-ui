# Samui overview places

The overview layer describes places, not architectural building records. Its `samui-place-*` IDs are never sent to building detail/research endpoints. No footprint has been inferred from a name or proximity. Markers are schematic illustrations, not photos of the objects.

| Display title | Source identity | Label anchor | Evidence |
| --- | --- | --- | --- |
| Ват Пхра Яй | OSM node 1367541218, version 11 | 9.5708299, 100.0598016 | Local `samui-osm-enrichment.json`, snapshot 2026-12-29T21:22:51Z; Thai name includes Wat Phra Yai; alias Big Buddha; `amenity:place_of_worship`. [OSM](https://www.openstreetmap.org/node/1367541218) |
| Ват Плай Лаем | OSM way 361509815, version 8 | 9.57152935, 100.06712305 | [OSM full way](https://api.openstreetmap.org/api/0.6/way/361509815/full.json), read 2027-01-02; `name:en=Wat Plai Laem`, `amenity=place_of_worship`, `tourism=attraction`; no building tag. Anchor is the centre of its bounds, not an entrance or footprint match. |
| Ват Бо Пхут | OSM node 1367541220, version 9 | 9.5558581, 100.0323264 | Same local snapshot; alias Wat Bo Phut, `amenity:place_of_worship`. [OSM](https://www.openstreetmap.org/node/1367541220) |
| Аэропорт Самуи | OSM way 476938595, version 29; ICAO VTSM | 9.5488888889, 100.0625 | [OSM full way](https://api.openstreetmap.org/api/0.6/way/476938595/full.json), read 2027-01-02; `aeroway=aerodrome`, `icao=VTSM`, `iata=USM`; no building tag. Anchor is CAAT's airport reference point `093256N 1000345E`, not a terminal: [CAAT AIP VTSM](https://aip.caat.or.th/2026-10-01-AIRAC/html/eAIP/VT-AD-2.VTSM-en-GB.html). |
| Ват Кхао Хуа Чук | OSM node 4258801490, version 6 | 9.5371439, 100.0588521 | [OSM node](https://api.openstreetmap.org/api/0.6/node/4258801490.json), read 2027-01-02; `name:en=Pagoda Khao Hua Jook`, `amenity=place_of_worship`. |

OSM data © OpenStreetMap contributors, ODbL. Local source and external primary responses were independently inspected by the reviewer. Russian labels transliterate the sourced place names; the prototype's illustrative positions were not copied.

The five places remain separate from building-category counts and filtering. Building filters continue to filter exact building records; overview markers retain their place scope and explicit source disclosure. Marker appearance `none`, `only photos`, and label visibility apply to the overview layer too. No photo is fabricated for these places. On tap, the place sheet provides the source and a map zoom action; choosing a building requires an explicit subsequent contour tap.
