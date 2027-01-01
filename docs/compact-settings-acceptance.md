# Compact settings acceptance

The owner chose «Компактные разделы» on 1 January 2027 and subsequently authorized production publication after green CI. This record covers implementation and prerelease acceptance for 7.18.0 in Liquid Glass. Classic keeps its previous settings page. Deployment and production verification are recorded in the release PR.

## Composition and behavior

| Item | Implementation and evidence |
| --- | --- |
| Compact overview | Account, application preferences, owner management and help; summary values come from saved state. No expense/statistics/version panel mounts on the overview. |
| Appearance | Theme segments, design previews, glass-density slider and existing motion preference. OS Reduce Motion remains authoritative. |
| Map and cities | Local representative style previews, persisted OSM/paper/calm/plan choice and existing city switches. OSM stays the default; no tile request from the previews. |
| Research | Three radio rows with canonical, always-visible accuracy explanations, existing beta switch and automatic-enrichment entry. Changing accuracy does not start research. |
| Owner sections | Existing expenses, automatic budget and experiments retain backend authorization and exact-session invalidation. They mount independently; Classic's all-panels mode remains the default API. |
| Drawing diagnostics | Statistics/reset and the problems log remain available. A failed statistics request cannot hide the independently confirmed reset action. Logs retain legacy notes on older backends. |
| Navigation/accessibility | Named routes, visible back action, Escape, scroll restoration, 44-point controls, separate semantic headings and actionable choices. The labelled back control becomes an icon when the compact sticky title appears. |
| Responsive layout | 320/390 widths, light/dark and text scale 1.7 covered by widget regression tests. Long labels wrap and choices switch to one column. |

## Visual comparison

Private reference: the `hub` variant of `steria-settings.html` in this conversation's local visualization folder. It was rendered in the browser and compared to the actual release-mode Flutter web build using a 390-pixel fixture frame. The reference phone grows with its contents; a fixed 390×844 frame additionally verifies ordinary scrolling.

The root, appearance, map, research and scrolled map header were inspected in light/dark where relevant. Independent review compared the rendered reference and final 390-pixel root side by side, and examined the saved 320-pixel root, management, expenses and Classic screenshots; no unresolved source/visual defect was found. Enlarged text was verified by widget tests, not independent browser screenshots. During comparison, row line heights and the root top inset were corrected to match the compact reference; the long sticky back label was corrected to prevent overlap. Browser accessibility inspection found and corrected semantic merging of a section heading with its only button/switch, and duplicate semantics on design/map choices.

Intentional differences from prototype placeholders: the current app version and actual account provider are shown; existing saved map/accuracy settings are retained; real authorized panels replace mock figures. The canonical accuracy explanations retain their full meaning. The existing global bottom navigation and Glass colors/surfaces are reused. The prototype's demonstration values do not change application defaults.

Local screenshots are in `steria-settings-preview/evidence` in the conversation workspace, kept out of the repository to preserve the private mockup. Screenshots use fabricated local account/expense fixtures. No production login, provider request or paid action was used. The preview server rejects mutations and blocks production access.

## Verification

- `flutter test --branch-coverage`: **1003/1003 passed**, after the final spacing/accessibility fixes.
- After merging the concurrent 7.16.1/7.17.0 updates from master, `flutter test --no-pub`: **1019/1019 passed** on `7ab4e52`; analysis and release build also passed again. The coverage measurement below is the redesign commit `e56d2f8` before that merge.
- `node --test test/update_bootstrap_test.js`: **5/5 passed**.
- `flutter analyze --no-fatal-infos --no-fatal-warnings`: completed with **0 errors, 12 pre-existing warnings and 311 info notices** (predominantly SDK deprecations). Changed test files separately have no errors or warnings.
- `flutter build web --release --no-wasm-dry-run --no-web-resources-cdn`: passed using a local fixture API origin for browser QA.
- `git diff --check`: clean.

Measured coverage intersects LCOV records with added lines from `git diff -U0` against the starting HEAD (`41b1836`), including the new controls file. No executable lines were excluded. See `compact-settings-coverage.json`.

| Scope | Executable lines | Branch records |
| --- | --- | --- |
| All changed production code | **582/585 (99.49%)** | **146/156 (93.59%)** |
| Complete compact settings page | **307/307 (100%)** | **80/80 (100%)** |
| Complete new settings controls | **189/189 (100%)** | **37/37 (100%)** |

The branch target is not met across every touched shared widget. Remaining records cover the old segmented callback, expense retry/date callbacks, a photo-review session-update path and the optional prefix in a sliver-based page. Two of the three uncovered lines belong to the retained old segmented callback; the third is expense retry. These gaps are reported without excluding them or claiming an unmeasured 99% branch result.

Physical iPhone/Safari/PWA behavior and device heating are not claimed by local browser/widget checks. Release 7.18.0 adds the version, user-facing highlights/full notes and a unique illustration; no production data changes or paid QA are authorized by this release.
