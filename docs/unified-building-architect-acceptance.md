# Unified building and architect acceptance

The owner approved the private interactive architect/building mockup on 1 January 2027. The full map building card is the canonical presentation for both map and ordinary routes. This latest instruction supersedes the older note that ordinary building pages keep a separate route toolbar. Starting revision: `1fa4d43` (7.21.0).

This document is an independent review checklist. **Implementation and release acceptance are pending.** Baseline inspection is not a passing result. No production requests, paid actions or device tests are implied by this record.

## Reference and visual composition

Private reference: `steria-architect-card.html` in this conversation's local visualization folder. Keep the HTML and screenshots out of the repository. Its St Isaac's Cathedral/Montferrand content is illustrative: do not import the sample biography, lifespan or work count as production facts.

| Acceptance item | Evidence required | Status |
| --- | --- | --- |
| Same building body | Search, map full card and architect-work destination use the same canonical facts/media presentation. Only the return destination and map detents differ. | Pending |
| Building composition | Full-width hero; facts page overlaps it by 38 px with 38 px top corners. Retain the existing canonical map card's proportional hero height, 20 px horizontal facts inset and 23 px title top inset. Center title at 24 px and year at 19 px. See the declared reference adaptation below. | Pending |
| Building hierarchy | Actual construction year appears once after the title; address is the first fact. Remaining known facts have thin separators. Exactly one reliability cat, owner-only supplement, photo attribution and nearby section remain available. No separate floating map button, route toolbar or glass fact panel. | Pending |
| Building controls | Back, drawing when allowed, and share use real 44-point targets. A plain title/year header takes over after scrolling. Header, safe-area inset and facts never overlap. Photo viewer, media switching and drawing caption remain usable. | Pending |
| Architect composition | Plain page and back control, city, canonical name and only supplied lifespan; readable biography, disclosure and source action; works separated by a hairline and rendered as compact photo/title/metadata rows. Preserve the reference spacing and hierarchy. | Pending |
| Honest content | Available works determine rows/count; loading, retry, empty and no-biography states remain distinct. Missing photo/biography/lifespan is not replaced by the prototype's sample data. | Pending |
| Responsive/accessibility | Compare actual 390 px reference and 320 px renders, light/dark, Glass/Classic, text scaling including 1.5+, keyboard, screen-reader names, focus and 44-point targets. No clipped title, back label, fact or work row. | Pending |
| Motion | Existing opening hero identity and Reduce Motion policy remain. Compare photo-to-card entry and reverse navigation; ensure content is readable immediately when morph is disabled. | Pending |

Declared reference adaptation: the owner's explicit instruction makes the existing full map card canonical. Its visible hero region remains 43% of the viewport height, with an additional 38 px painted under the overlapping facts page. The illustrative HTML uses a fixed 344 px photo and no fixed phone viewport height. Therefore the implementation deliberately preserves responsive map proportions rather than matching that fixed photo height (at 390×844, facts start near y363 rather than the HTML's y306). Compare the remaining hierarchy, spacing and shape without claiming a pixel-perfect whole-phone match. This choice was reviewed with the coordinating implementer; it is not evidence of a separately approved new user exception.

The same canonical-map instruction also preserves established details verified against base `69e3aae`: the title/year gap is 3 px (HTML: 6), the year/facts gap is 14 px (HTML: 24), and `SheetFactRow` does not add the HTML's extra 3 px label/value gap. Current and original purpose remain distinct canonical fact rows with their own labels/evidence, rather than turning original purpose into the HTML's muted subline. The existing supplement row has a trailing chevron and no decorative leading plus. These are unchanged map-card choices, not regressions introduced by unifying the route. Retaining this existing reference follows the owner's instruction that the map is the standard; no new source-data or control exception is inferred.

## Navigation and retained state

| Scenario | Required result | Status |
| --- | --- | --- |
| Map → building A → architect → building B → Back twice | Return through architect to A with each page's previous scroll; keep exact city/feature identity and original map selection, camera and filter. | Pending |
| Search → A → architect → B → Back to search | Same building/architect composition; retain search query, loaded results, exact selected row and list scroll. Ordinary back labels must describe the actual destination. | Pending |
| Map full → Back/Escape/system Back | Pop an internal step first; at root collapse to the prior card over the map before closing. Never close the whole sheet from a nested source/architect/nearby step. | Pending |
| Partial/full transitions | No architect or action step can open from a hidden/partial full body. Collapse/reopen preserves internal history and scroll; no hidden read/polling restarts. | Pending |
| Exact identity replacements | Rapid selection, city/filter/session changes and delayed replies cannot restore an old building, architect result or media. | Pending |
| Secondary sheets | Sources, reliability, supplement, biography sources, drawing choice and nearby return to the immediately previous page. Existing typed results are delivered to the correct caller. | Pending |
| Drawing-history entry | Preserve `drawingFirst` and `approximateFirst` so an explicitly opened variant remains selected; retain existing ready-media bytes and photo viewer behavior. | Pending |

## Canonical facts, access and request boundaries

| Invariant | Required evidence | Status |
| --- | --- | --- |
| One data adapter | Reuse `BuildingCardLoader`, its accuracy projection and existing request/memo gates. Presenters must not duplicate per-city research or reconstruct filtered values from seed fields. | Pending |
| All real facts survive | Preserve construction years, distinct opening date (`opened`), floors, series, style, current/original purpose, address and architect when provided. Unknown, conflict and accuracy-hidden states retain their labels and sources. | Pending |
| Evidence survives | Preserve source/site-scope context from `ReviewedPlaceSummary`, read state from `CardReadStatus`, canonical field provenance, photo author/license/source and exact reference-photo panel. Disclosures cannot reveal filtered values. | Pending |
| Stable updates | Late exact facts update the current card without jumping content during touch/scroll or rebuilding internal history. A late name update also updates back/sticky titles. | Pending |
| Owner entry | Map entry still requires actual settled full state; ordinary opening retains established defer/route admission. Full-body reuse alone must not start entry earlier. Explicit draw/search controls retain existing admission and duplicate guards. | Pending |
| Media reads | A real settled/read gate controls sheet-mode media, which can read all offered stored variants. Partial/hidden/stale cards do not poll; cached ready drawings remain usable without an unnecessary reread. | Pending |
| Signed-in guest | Same stored, precision-filtered facts/photos/ready drawings and stored biography/works as owner. No supplement, draw/start, prompt, research history/trace or paid biography action. Guest must never obtain entry permission or poll an in-progress job. | Pending |
| Session isolation | Role/sign-out/access-epoch changes retire mounted pages, caches, pending biography/works/media replies and action callbacks before a new session can observe them. | Pending |
| Architect matching | Outside Petersburg use full exact source credit within the city. Never split joint signatures, merge namesakes, infer a biography or present matching buildings as a verified biography. Preserve the source-scope warning. | Pending |
| No unapproved paid QA | Use mock requests and verified read-only fixtures. Opening, back, scrolling, theme changes or accuracy changes in QA must not require a real paid provider action. | Pending |

## Verification record

Record the exact tested revision, commands, counts and measured coverage after implementation. A passing source review does not replace browser comparison or green CI for the release head.

- Targeted widget regression candidates: building-sheet navigation/host/full-content/read gates; house morph and drawing-history entry; architect/biography/city architect matching; facts/search-result/precision parity and session invalidation.
- Add behavioral coverage for the new cross-origin chain and any newly shared adapter; avoid tests that only repeat implementation text.
- Run full Flutter tests, analysis and web build; run project JavaScript checks as appropriate. Capture existing warnings separately from introduced errors.
- Measure coverage for changed production lines/branches with denominator and method; do not infer a percentage from passing tests.
- Save private real-build screenshots beside reference captures, including both initial and scrolled states, every relevant mockup variant, responsive and accessible states. Record each deviation and an independent rerun after correction.
- For a release, require green CI on the exact head, consistent version/history/art, and post-deployment read-only interaction checks. Physical iPhone/Safari/PWA behavior, heating and real paid success remain unverified unless separately exercised.

### Independent findings

Baseline risks communicated before implementation: preserve ordinary hero/morph and explicit media variant selection; do not replace real settled/entry gates with unconditional truth; retain site-scope evidence/read-state widgets; preserve v7.21 owner/guest and exact-session boundaries. Resolution and final visual evidence remain pending.

During source review of the architect body, the thumbnail was initially the old 68×68 square rather than the approved 76×94 portrait. It now accepts optional dimensions while other thumbnail callers retain their previous defaults; enlarged text uses the mock's 65×82 variant. This correction has been reviewed in source; rendered comparison is still pending.

Adding biography to the map's retained internal navigation exposed a potential hidden polling path: its timer could continue after collapse or another building step. `ArchitectDetailBody.readGate` now reaches `ArchitectBiography`, which combines the supplied gate with the current route, cancels timers while hidden, and resumes GET-only reads. The new targeted test covers initially closed gate, writing→collapse→resume and covered route→Back. Source and test assertions have been independently reviewed; map-host wiring and real-build navigation remain to be checked. The implementing agent reports 22 passing architect/biography tests; that count is not yet an independent rerun or full-suite result.

The integration source review subsequently confirmed the shared full body retains all canonical fact fields, read-state/site-evidence widgets, photo attribution/reference panels, hero identity and both explicit media-selection flags. Ordinary media/nearby reads wait for route completion and visibility. Internal same-identity work selection now creates a distinct history entry while reusing the exact cached snapshot, so Back can restore the architect rather than retry the current card.

A second lifecycle finding was the hidden root building underneath an internal architect/source step: the host's physical full-settle flag alone remained true. `BuildingDetailPage` now derives its effective gate from physical full settle **and** current nested route **and** completed arrival. The copied presentation sends that gate to media/nearby, and the map loader receives it for research. Host and animation listeners are updated/removed across widget lifecycle. This correction has been independently reviewed in source; a runtime regression check and visual navigation comparison remain pending.

The common architect header has also been reviewed in source, replacing the differing ordinary AppBar and internal text-button header. Targeted tests were strengthened after review: guest input explicitly requests entry but verifies suppression and authenticated stored data, and same-identity Back restores a nonzero architect scroll offset. The implementing agent reports **35 passing targeted tests across four files** after those changes. Assertions and fixtures have been independently reviewed; the independent reviewer has not rerun Flutter, and full-suite results are recorded separately when available.

### Independent screenshot comparison — 2 January 2027

Scope: the reviewer opened all four supplied local JPEGs from the private preview's `evidence/` directory. This is an independent image comparison of the coordinating agent's real-build fixture captures, not an independent browser interaction or a production-data check. Screenshots and reference HTML remain outside the repository.

| Pair | Observed result | Disposition |
| --- | --- | --- |
| `reference-architect-390-light.jpg` / `architect-search-390-glass-light-before.jpg` | Same single compact header, 20 px content inset, city/name/lifespan/biography/works hierarchy, thin work separator and portrait work thumbnail. Work image and text columns align with the reference. | Structural match at 390 px, Glass/light/search only. |
| Same architect pair: name | The build fits the full name on one line; the approved reference presents it on two. The build's lifespan and biography consequently begin about one title line earlier. | Correction reported in progress; replacement screenshot still required. |
| Same architect pair: collapsed biography | The build includes the beginning of paragraph two and an ellipsis below the complete introductory paragraph. The reference's collapsed state contains only the introduction. | Correction reported in progress; verify collapsed and expanded states after rebuild. |
| Same architect pair: work metadata | The build joins address and year with a middle dot, splitting `1818–1858` across lines. The reference puts the intact year range below the address. | Correction reported in progress; verify narrow/enlarged text too. |
| Same architect pair: count/content | The build says `Зданий в базе: 1`, whereas the HTML says `1 в примере`. The prototype phone's home-indicator decoration is absent from the app. | Intentional: show supplied count and application content, not prototype-only explanatory text or device chrome. |
| `reference-building-390-light.jpg` / `building-search-390-glass-light.jpg` | Full-width photo, opaque top-rounded facts page, centered title and single year, address first, separated fact rows, linked architect and one reliability cat are visible. | Matches the established map-card composition. The 43% hero and the retained 3/14/0 spacing are the declared canonical adaptations above. |
| Same building pair: lower content | The reference reaches attribution within the frame; the taller canonical hero and separate original-purpose row put the build's supplement near the bottom crop. | Not evidence that attribution/nearby are missing. A scrolled real-build capture and interaction are still required. |

The three architect deviations are the actionable findings from this before-correction comparison. No after-correction visual acceptance is recorded yet. These four static captures do not verify map/search parity, nested Back, source/accuracy sheets, photo viewer, 320 px, large text, dark/Classic, guest restrictions, keyboard/accessibility, or motion. Existing automated results and later browser evidence must be recorded separately rather than inferred from these images.

### Later independent regression verification

The root-visibility correction was subsequently refined in source: media/nearby use the effective root-visible `_full` gate, while research uses `_research`, which also admits a genuinely visible supplement inside a physically settled full host. This preserves explicit research from the supplement without reopening hidden root media polling. The supplement also forwards the existing read-only OSM evidence snapshot and latest card, and its facts have an inner transparent Material boundary. These corrections were independently inspected in source; their runtime evidence belongs to the dedicated visibility/evidence tests and the coordinating full-suite record.

The earlier source-review-only statements above are historical checkpoints. The reviewer subsequently ran the migrated card/fact suites and the focused hero/surface tests, preserved their exact request and return assertions, and reproduced a genuine 52 px held-reading jump in the centered card when its loading status disappeared. Reusing the existing reserved/anchored `afterPrimary` wrapper in both presentations fixed that regression; the focused before/after check and the final 24-test hero/surface run passed. The separate 1.35 px movement in the older test was platform overscroll caused by its obsolete end-of-list gesture setup; retaining gesture headroom fixed the setup without widening the 1 px reading tolerance.

Further lifecycle/motion tests passed (17 tests across `phase3_card_surface_test.dart` and `building_detail_lifecycle_test.dart`): OS Reduce Motion interrupts an active media return, a new contact takes over the return and reverse drag releases it, replacement host gates retire old listeners, a new exact house gets a fresh nearby read, stale old-house replies stay hidden, and retained visibility callbacks remain harmless after disposal. Union with the preceding full-suite coverage measured `BuildingDetailPage` at 205/206 executable lines and 61/62 instrumented branches. The remaining line/branch handles negative scroll metrics, which the current explicit `ClampingScrollPhysics` cannot produce; no artificial internal-metrics test was added merely to fill that denominator.
