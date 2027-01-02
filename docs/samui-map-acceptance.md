# Samui map landmarks acceptance

The owner approved the Samui map repair on 2 January 2027 and explicitly requested separate agents with coordinator status. Starting UI revision: `853cb53` (7.28.0). This is an independent reviewer record, not a claim that the implementation or release has passed. **Acceptance is pending implementation, tests, built-browser comparison, exact-head CI and post-publication verification.**

## Approved scope and reference

The private supplied mock shows an overview of northeastern Samui, four temple landmarks and the airport, quiet building geometry, clear labels, top city/account controls and bottom search/zoom/location controls. Keep the source image private; do not add it to the repository.

The approved repair separates overview landmarks from the detailed building viewport, preserves verified place identities, adds an appropriate first-open overview while retaining saved camera state, fixes same-name suppression, and diagnoses/recoverably handles the failing vector basemap. Existing account/access/accuracy/paid-action guards remain. The existing opt-in map home remains off by default. Birds and the mock's decorative profile/clock are not newly approved functional scope.

The mock's map geometry and landmark placement are illustrative, not a geographic source: Wat Phra Yai appears offshore, and Wat Bo Phut is displayed closer to Bang Rak than its verified point. The built map must retain the real coordinates below instead of moving places to match the picture. This necessary geographic correction must be stated in visual comparison, without claiming pixel-perfect map placement.

## Independently verified landmark evidence

The local building extract has 9,463 footprints. It does not justify treating the five overview places as exact buildings or attaching them to nearby unnamed footprints. The independent reviewer checked the local OSM enrichment and the primary OSM API; search-result aggregators were used only to discover the remaining OSM identities. The airport also has an official aviation source.

| Place | Primary identity and scope | Verified position / anchor | Evidence |
| --- | --- | --- | --- |
| Wat Phra Yai / Big Buddha | OSM node `1367541218`, version 11; `amenity:place_of_worship` POI, not a building | 9.5708299, 100.0598016 | Local `samui-osm-enrichment.json`, POI 258, snapshot `2026-12-29T21:22:51Z`; [OSM object](https://www.openstreetmap.org/node/1367541218) |
| Wat Bo Phut | OSM node `1367541220`, version 9; `amenity:place_of_worship` POI, not a building | 9.5558581, 100.0323264 | Same local snapshot, POI 259; [OSM object](https://www.openstreetmap.org/node/1367541220) |
| Wat Plai Laem | OSM way `361509815`, version 8; place-of-worship/attraction site, no `building` tag | Site bounds 9.5703193, 100.0661883 – 9.5727394, 100.0680578; derived bounding-box label anchor 9.57152935, 100.06712305 | [Primary complete OSM object](https://api.openstreetmap.org/api/0.6/way/361509815/full.json), inspected 2 January 2027; `name:en=Wat Plai Laem`, Wikidata `Q15980279` |
| Wat Khao Hua Chuk | OSM node `4258801490`, version 6; place-of-worship POI, not a building | 9.5371439, 100.0588521 | [Primary OSM object](https://api.openstreetmap.org/api/0.6/node/4258801490.json), inspected 2 January 2027; `name:en=Pagoda Khao Hua Jook` |
| Samui Airport | OSM way `476938595`, version 29; `aeroway=aerodrome`, ICAO `VTSM`, IATA `USM`; airport site, not terminal building | Official airport reference point 09°32′56″N 100°03′45″E = 9.5488889, 100.0625. This is a runway reference point, not an entrance or routing destination. | [Primary complete OSM object](https://api.openstreetmap.org/api/0.6/way/476938595/full.json), inspected 2 January 2027; [CAAT AIP VTSM AD 2.2](https://aip.caat.or.th/2026-10-01-AIRAC/html/eAIP/VT-AD-2.VTSM-en-GB.html) |

All OSM evidence is attributed to OpenStreetMap contributors under ODbL. Russian labels are editorial display names for those exact places, not imported building facts. Do not infer a building year, architect, construction history, photo, opening hours, fee, route entrance or exact footprint from this registry. Place identities must not enter the architectural catalogue or a paid building-research endpoint.

## Acceptance checklist

| Item | Required evidence | Status |
| --- | --- | --- |
| Low-zoom landmarks | At overview zoom below 15, verified landmark markers remain present even when ordinary building tiles are absent/cleared; no mass building fetch to simulate overview. | Independent real-host tests: all five at 390 Glass/light and 320 Classic/dark 150%; no building-viewport GET below 15. Built-browser proof pending. |
| Exact place selection | Each landmark opens its own read-only place information with source attribution, or an explicitly verified building link. No nearest-building substitution or artificial feature ID sent to building APIs. | Source review: all five registry IDs/coordinates match independent evidence; site sheet has source and zoom actions only. Runtime integration pending. |
| Detailed buildings | High zoom retains exact existing contour/point selection, shared building sheet, source/accuracy projection and account isolation. | Independent host test: explicit place zoom → exact polygon pointer tap → matching detail GET → medium building; next visible place retires the building before opening its source sheet. Existing full-suite regression results pending. |
| First-open camera | Unsaved new-map-home Samui fits the verified overview to available size; restored camera, manual navigation, search result and geolocation choices take precedence. Other cities and legacy map behavior remain intact. | Independent host tests pass initial fit, remembered 16.8 camera across design remount, explicit Overview return, and stale city/access zoom guards. Existing search/geolocation/legacy regressions pending full suite. |
| Marker hierarchy | Illustrated temple/airport landmarks are distinguishable and have readable names. Ordinary buildings are quieter. Overlapping labels are handled spatially; distinct same-name objects remain selectable. | Pending |
| Filters and preferences | Landmark visibility has intentional semantics with ordinary fact filters, marker style/labels/photo-only preferences and selected pins; no false photo or fact evidence. | Pending |
| Basemap failure | Reproduced cause is distinguished from hypotheses. Fallback is visible and preserves stored style/camera/selection/filter. Recovery is bounded and cannot retry indefinitely or dispose another generation's style. | Independent root host test passes manual retry with disabled in-flight button, retained raster, unchanged camera and saved style, and all five markers after success. Implementer reports 19/19 basemap tests including client cancellation and stale/timeout/style races. Actual external browser recovery still pending. |
| Responsive visuals | Actual built UI compared to the private reference, Glass/Classic, light/dark, 320/390 widths, enlarged text. No clipping, overlapping map controls or hidden attribution. | Pending |
| Keyboard/accessibility | Named 44-point interactive targets, focus and Escape/Back dismissal, meaningful source actions, no keyboard trap or decorative semantics. | Independent host tests pass place Escape dismissal in both designs; exact close-pair visible icon taps pass. Full screen-reader/device operation remains unverified. |
| Motion | App and OS Reduce Motion continue to apply. No idle animation, per-frame geometry rebuild or paid/admission side effect. | Pending |
| Access/network | Owner and signed-in guest can read the same place data. Signed-out app stays gated. Initial render, camera movement, place open/close and error recovery dispatch no paid research. | Independent host tests make no non-GET requests or building requests containing a place ID; access-epoch invalidation suppresses late place zoom. Source layer is role-neutral inside the existing gated shell. Full gate regressions and isolated-browser audit pending. |
| Release | Full project tests, analysis and web build, measured changed-code coverage, independent review, exact-head green CI, version/release notes and real post-deploy browser flow. | Pending |

## Verification and limitations

- Reviewer inspected the supplied private mock and independently verified all five place identities/coordinates. No implementation, automated test or browser acceptance is inferred from that data review.
- Reviewer has not changed production code or run paid actions. The reviewer owns this record and `test/samui_map_overview_test.dart`.
- Physical iPhone/Safari/PWA, full screen-reader operation and real-device performance are unverified unless later explicitly recorded.
- Production failure observed by the coordinator before this repair: new vector map unavailable, fallback OSM active; markers disappear below the building-detail threshold. The precise vector failure cause was not established in that initial observation.

## Early independent review findings

- Close-pair geometry: Wat Phra Yai and Wat Plai Laem are nearly at the same latitude. A naive 120-pixel label collision rule would remove one at overview scale. The implementer added above/below label placement with geographic icon anchors unchanged; built visual proof remains pending.
- The first overview widget used a full 120-pixel-wide pressable parent even when only a narrow icon was visibly occupied. The reviewer identified overlapping invisible hit regions for this close pair. The implementer changed it to separate actual icon/label targets and committed to coordinate-based pointer tests. The fix is not yet accepted without those results.
- Basemap diagnosis is scoped: CLI source probing received headers but stalled on the TileJSON body twice, consistent with the 12-second loading deadline. The original browser failure's precise cause is unproven. Recovery and cancellation may be verified independently of external-provider reliability; release language must not claim that provider availability is fixed.

## Independent integration regression run

`test/samui_map_overview_test.dart`: **7/7 passed**, log `/tmp/samui-review-integration.log`. The reviewer wrote and ran this suite independently of production implementation. It mounts the existing `launch` application host with real map/camera/sheets and mocked read-only backend responses. It covers the low-zoom five-place paths in two representative design/theme/size combinations, saved camera, exact high-zoom contour selection and building-to-place replacement, city/access invalidation, and root basemap recovery. It does not substitute for the coordinator's built-browser screenshot and pointer checks.

Test-harness corrections: explicitly configured read-only native tile-cache directory, tapped actual visible icon centres (the close-pair layout uses geographic leader lines), and moved the synthetic target building south of the place so the place remains exposed above the medium card. The initial hidden-icon click failure was a test placing its target behind the existing sheet, not a new production fix.


## Built-browser and accessibility review follow-up

The reviewer inspected the coordinator's actual 390×844 Glass/light fallback screenshot against the private mock. All five places were present and geographic placement was reasonable, but Wat Plai Laem's label was hidden beneath the fallback status banner. This was a real visual blocker; the coordinator increased the overview's top reservation. The map canvas also excludes semantics, so marker-level semantic labels alone did not provide an accessible path in the full app. The coordinator added an outside-canvas **Места** button and source-linked place list.

Independent full-host regression additions cover fallback-banner clearance for all five icons and labels at Glass390/100% and Classic320/170%, plus actual keyboard Tab→Enter from the outside-canvas Places button to a named list row, source sheet and Escape dismissal. The keyboard route passed with semantics enabled and no building-detail/paid requests. The Glass fallback clearance passed. **Classic320/170% remains a known defect, explicitly deferred by the owner on 2 January 2027**: the status message and retry button share a narrow row, causing the message to wrap nearly one glyph per line in the native test font; the measured status bottom is 936px on an 844px screen. A captured native frame confirms real banner expansion, not merely an incorrect bounds measurement. The latest unskipped run is **9 passed / 1 failed**. At the owner’s explicit request to defer this fix for separate delegation, only this new Classic320/170% case is marked skipped; its assertions and reproducing body are unchanged. This is a documented scope deferral, **not acceptance of the defective layout**. See [the delegated follow-up](samui-banner-followup.md). After the fix, remove that skip and verify both the strict regression and actual browser frames; no post-skip run is claimed here.


## Release candidate 7.30.0 — coordinator results

The owner explicitly requested pushing and releasing the current scope, deferring the narrow/enlarged-text fallback-banner defect for delegation. The unchanged reproducer is retained with one documented skip; see `samui-banner-followup.md`. This is a scope exception, not complete visual acceptance.

The branch was rebased by fast-forwarding the clean base to UI `88bfc21` (7.29.0) before applying this change. Existing 7.29.0 notes/art were preserved. Public backend `/v1/version` reported 0.51.0, matching backend `fe9fe9a`; the already deployed Mytishchi source/estimated-year changes are described in the current notes. This branch changes no backend code.

Local analysis passed with the repository's nonfatal warning/info settings; the web build passed. Full native suite with branch coverage initially reported 1,358 passed, one explicitly deferred skip, and one obsolete building-marker fixture failure (ambiguous all-icons finder after adding overview landmarks). The fixture was updated to restore an exact high-zoom building camera and target that exact building marker; original dismiss/card assertions are retained. Exact-head CI remains the release gate.

Measured changed executable Dart logic versus `88bfc21`: **255/255 lines (100%) and 72/80 instrumented branches (90%)** from the full suite. This is below the 99% branch target and is not claimed as 99% overall coverage. Remaining uncovered branches are defensive mounted/single-flight/route/geo guards and one provider-failure callback; no coverage exclusions were added. The skipped banner scenario is a separate known visual defect. Native coverage does not establish physical-device rendering or provider availability.

Actual local browser evidence before the final narrow-text deferral confirms all five places on the 390px Glass/light OSM fallback and a source-only place sheet with Escape dismissal. Independent review identified the label/banner overlap and the outside-canvas accessibility gap; overview padding and the accessible Places list were added. Final all-theme responsive browser acceptance is incomplete; it is not claimed by this release exception.


## Deferred narrow-banner follow-up — 7.30.1 candidate (PR #150)

The 7.30.0 scope exception above is retained as historical evidence. The owner explicitly delegated only the banner correction, then approved the minimum release metadata for 7.30.1. No change to place identities, backend, photo/search behavior, camera or filter semantics is part of this follow-up.

Independent candidate acceptance was recorded for implementation head `6d48d1b28c8d286ff19dc7ccf1a2156c2fa335a7` (before the release-only metadata commit). The original skipped reproducer is re-enabled without weakening its assertions. Native Samui suite: **25/25 passed**, including all 16 combinations of Classic/Glass, light/dark, widths 320/390 px and text scale 100/170%. The existing actual compiled Chrome harness also passed **16/16** combinations, plus 32 earlier regression scenarios. The independent reviewer inspected all 64 Chrome frames (failed, retrying, recovered and places list) and checked measured geometry and telemetry for all states. Classic 320 px / 170% status bottom in the failed frame was 201 px; Glass was 193 px. All five place icons and labels remained visible, distinct and outside the status pane, with the button readable. Retry was disabled while in flight and retained camera, filter and selection; the recorded style-load count was 1 → 2 → 2. The simulated provider failure is not evidence that an external provider's availability improved.

Exact implementation-head CI: [main](https://github.com/steria-team/steria-ui/actions/runs/53284933163), [map style](https://github.com/steria-team/steria-ui/actions/runs/53284933114), [map filter](https://github.com/steria-team/steria-ui/actions/runs/53284933087), [map browser/performance](https://github.com/steria-team/steria-ui/actions/runs/53284933127); all applicable workflows passed. Browser evidence artifact ID 18460939185. The existing coverage targets did not instrument the complete new Samui matrix; **complete changed-code coverage has not been measured**. No 99% claim is made. Physical iPhone/Safari/VoiceOver and external provider outage behavior remain unverified. The existing long geographic leader lines and older compact control-caption ellipses at large text are unchanged scope; accessible controls and the places list remain available.

Release-only metadata changes include the version, one scoped history entry and unique original artwork. The final exact-head CI, independent review and public post-deployment smoke are separate gates; this pre-publication record does not claim they passed.
