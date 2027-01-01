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
