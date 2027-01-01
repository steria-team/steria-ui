# Map style first release — acceptance checklist

No release until the normal CI plus focused style tests and actual built-web checks pass. Retain old OSM default (the proposed Paper default is not approved). The isolated map feasibility experiment used Flutter 3.50.4 / flutter_map 8.4.0 / flutter_map_vector_tiles 2.12.0 on real public OpenFreeMap and OSM tiles: exact paper style compiled and rendered with readable Russian labels, forced OpenFreeMap request failure showed OSM fallback. Headless SwiftShader ABBA inter-frame p95 was OSM 16.8/16.7 ms and Paper 16.8/16.7 ms at 390×700; this is a software-rendered map-only proxy, not a physical iPhone measurement or full Steria acceptance.

The initial actual-app headless fixture (screen labels) missed the legacy inter-frame budget: p95 ~50 vs 33.4 ms, and NYC labels were absent. A one-line trial of tile-cached labels on the same exact app passed two ABBA cycles at 390×844: Paper p95 16.8 ms all four sessions vs OSM16.7/16.8/16.7/16.7; zero intervals >33.4 ms, one mocked map read per session, 11 vs 15 public map requests. NYC, Russian, Thai labels were visually present. These are isolated fixture results, not a phone or post-deployment measurement. Tile-cached labels turn with the map, and a tile edge can clip a label; reassess performance and readability together before changing label mode.

After deployment check the actual web app, not a mockup:
- [ ] Four settings choices (Paper, Calm, Plan, Previous), light/dark and both designs, settings immediately effective and persisted after reload.
- [ ] Preserve camera, zoom, current filter and selected exact building across style changes; same hit identity at rounded corners and courtyards, including narrow sides and ambiguous overlaps.
- [ ] Every advertised city renders vector styles, labels Russian, Thai (Bangkok and Samui) and NYC legible, nearby card map same appearance and numbered markers legible.
- [ ] Appearance controls usable with 320 width, large text, VoiceOver/keyboard; selected state announced. Existing filter and legend behavior stays unchanged in this PR.
- [ ] On OpenFreeMap unavailability old OSM appears with Russian notice and choice remains saved; narrow NYC attribution and coverage controls have real hit targets ≥44 points and never overlap coverage or zoom controls; coverage sheet scrolls to the last source and each source link is visible/clickable (OpenFreeMap, OpenMapTiles, OSM and city-specific source).
- [ ] Existing OSM appearance unchanged; no auth or paid requests to tile hosts. No provider or backend mutation caused by style change.
- [ ] Actual same-version browser pan/zoom comparison using tool/perf/bench.js and real iPhone smoothness/heat separately, not inferred from the standalone probe.
- [ ] Main app smoke both designs plus post-release regressions, fix bugs then rerun. Report unverified items as not passed.
- [ ] Filter multiselect/shutter and their accessibility/320 acceptance belong to the separate filters release, not this change.
