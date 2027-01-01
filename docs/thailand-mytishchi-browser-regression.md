# Mytishchi browser regression in the combined Thailand release

The external Mytishchi 7.22.0 release, its independent acceptance
(`docs/mytishchi-drawings-acceptance.md`), and the existing Web fixture
`tool/perf/mytishchi_drawings_browser.dart` are preserved unchanged.

On Thailand draft `fa20936828e8b56f3691c013e4a46a8d17aa36ed`, GitHub CI
run 53185985414 passed all four native shards (1143 tests), targeted native
coverage and compilation. The live Chromium log was inspected read-only
after 10m55s in the browser step: lines 210–261 showed successful Bangkok
card checks; line 270 started `mytishchi_drawings_parity_test.html`, DDC
loaded 1801 scripts, line 278 said "Connecting channel for suite
http://localhost:35365/mytishchi_drawings_parity_test.html", and there was
no result from that suite at the time. This is an observed stall before
the first test result in the native widget-test Chrome harness, not an
observed assertion failure or a passing browser run. Its precise cause
was not established. The native drawing parity uses asset precaching
and image decoding via `tester.runAsync`; the standalone Web fixture
was already designed and independently accepted for real browser use.

Retain the complete native drawing parity test in the full shards and
targeted coverage. Retain the complete Thailand/result deterministic
Chromium suites. Replace only the newly added attempt to run the native
Mytishchi widget suite under the Flutter Chrome harness with actual
Playwright Chromium acceptance against the existing compiled Web fixture.
No upstream network is allowed: compile with local Web resources and
synthetic `STERIA_API_URL=https://steria-fixture.invalid`, serve only
loopback, route abort any external HTTP request, and require no denied
fixture requests. MockClient records only the synthetic session and
exact Mytishchi building identity. No paid provider requests are made.

The new runner covers two designs (320px Glass dark and 390px Classic
light), owner lost-response/cancel/check/reopen/ready, guest cached all
three variants/theme/reopen, guest unfinished no polling, and owner
server refusal. The owner chooses classic or beta by design; one mock
POST is required, with no repeat on unknown result. Guest and refusal
cases require zero POST. The runner uses real accessibility and pointer
actions, bounded waits, screenshots and a JSON assertion report; errors
or unexpected requests fail the job. The existing native suite covers
all three explicit variants and the exact HTTP intent/identity.
The fresh CI must pass before release; this note does not assert that it
has passed.

The first standalone Web run (`1b247350`, CI 53187865333) completed
198 native targeted tests and 40 Thailand/result Chromium tests, then
failed building the no-CDN fixture because the project's intentionally
trimmed Flutter cache had removed the SDK's bundled
`engine/src/flutter/txt/third_party/fonts/Roboto-Regular.ttf`. No
Playwright assertions were executed. The fixture build now restores only
that tracked font directory from its exact pinned Flutter SDK Git HEAD
before building; no third-party font URL, CDN or application network
fallback is used.
