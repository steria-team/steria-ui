# Samui fallback banner — delegated follow-up

Status: known defect explicitly deferred by the owner on 2 January 2027. This layout is not accepted; deferral allows the remaining Samui work to be released separately.

## Reproduction

Enable the new map home, choose Samui, Classic dark theme, 320×844 viewport and 170% text. Select Calm style and simulate style-loading failure. In `CityMapPage`, the fallback message and «Повторить» share a narrow row. The button consumes the available width, the message wraps nearly one glyph per line, and the status pane extends to y=936 on an 844px screen, covering the places.

The independent native screenshot `/tmp/samui-review-classic170.png` confirmed the expansion. Native test fonts amplify width; verify real browser fonts as well. Private reference artwork must remain outside the repository.

## Fix scope

Make the status message/action layout adapt to narrow widths and enlarged text, for example placing the retry action below the message. Reserve actual status height when positioning landmark labels/icons so the expanded banner cannot cover them. Preserve all five verified place coordinates, saved camera, visible raster fallback, single-flight retry, account/access guards and keyboard access through «Места».

Relevant code: `lib/ui/widgets/city_map_page.dart` status pane and overview marker padding. Check the analogous nearby-map banner in `lib/ui/widgets/house_map.dart` if sharing the fix.

## Acceptance

- Remove ONLY the targeted skip on `classic fallback banner clears all five icons and labels` in `test/samui_map_overview_test.dart`; keep its existing assertions. Run `flutter test test/samui_map_overview_test.dart` and require all 10 cases to pass.
- At 320/390 widths, Classic/Glass, light/dark and 100/170% text: all five overview icons and labels remain visible outside the status pane; no clipped retry button, overflow or blocked search/location/attribution.
- Verify loading, failed and recovered style states, and that retry remains disabled while in flight without camera/style reset.
- Capture actual built-browser frames with real fonts. Record device/screen-reader limitations honestly and update `docs/samui-map-acceptance.md` after verification.

Before deferral the independent suite reported 9 passed / 1 failed. Only the documented Classic320/170% case is skipped; the Glass fallback and real keyboard/list checks remain enabled.
