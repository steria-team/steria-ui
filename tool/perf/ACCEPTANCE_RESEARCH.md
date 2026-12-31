# Steria UI performance acceptance (research-only)

Do not merge this branch or publish these artifacts to production. It adds a dedicated research workflow that only triggers on `research/ui-perf-phase1`. Existing master workflow unchanged.

## Exact immutable inputs

| Label | UI commit | push run | web artifact | raw zip SHA-256 |
|---|---|---|---|---|
| 6.2.0 (spec baseline) | a7f3f19e5f9f1000357cb9df3949364ab11190ea | 52945720334 | 18321498630 | 847d686fe077060a22ba1c6dd91069ac1f5248eb37a871bcf926097029135387 |
| 7.0.0 (exact green phase-1 PR93) | 93f0ebb6d724e3078cb9b3f47d4846dccec14a77 | 52957281480 | 18327570090 | a0b3e97c70d09c912fe393bcf70288db4b9e9fed7c030a9edb9022d203838c0d |

Historical baseline/control connector downloads were individually SHA-256 validated before preparation. Candidate is pinned to the exact all-green PR build artifact; this separate runner validates its ZIP against the published digest. Workflow verifies raw archive digests again and version.json. A phase-1 candidate must use its own exact CI web artifact + SHA, paired with baseline on the same runner; never compare absolute numbers from separate runners.

## Protocol

- Original `tool/perf/bench.js` is unchanged at both inputs. It was not safe after owner auth because it only mocked OpenStreetMap tiles and nearby results. This research harness retains 390×844 CSS pixels, DPR3, touch/mobile, locale ru-RU, headless Chrome SwiftShader, static same SPB home building assets, same controlled scroll and tab/card actions, draw-task counting and renderer/GPU-process CPU counters.
- A fresh isolated browser for each run; fake fixture owner token, fake owner acknowledgement, seeded same city catalogue/settings, no real accounts. All external requests intercepted; only exact loopback asset server continues. Explicit all-method write deny; route unknown API reads locally 404. Host resolver fail-closed for external DNS and service workers blocked. Local asset fallback for CanvasKit CDN; intercept map tiles using the same bundled icon as original harness. No live backend, map, provider or source requests.
- The app's own accessibility semantics enabled to prove real user routes; overhead is included in both versions. Assertions prevent reporting a scenario when target routes aren't observed. The smoke runs each exact version once with shortened sequences to validate fixture and route states. Full runs execute each paired version twice in ABBA order on same runner. Repeat candidate comparison on same runner, not by comparing across different runs.
- For the agreed existing benchmark metric, measure process CPU-time deltas from CDP SystemInfo.getProcessInfo divided by WebGL draw-task groups. GPU-process CPU-time under SwiftShader is an emulator workload proxy, **not physical GPU utilization, GPU time or heat**. Report renderer and GPU proxy separately, combined CPU/frame and CPU/s, frame/draw count. Frames here are draw-task groups (not display presentations). Zero frames has no per-frame denominator.
- Instrument only app RAF callbacks, no extra RAF loop. Raw app active callback p95 excludes >250 ms intervals, which are reported separately (deliberate pauses and possible jank); count >16.7 ms. First WebGL draw after actual touch pointerdown is a renderer response proxy, not display latency. No claim 60 FPS on physical iPhone.
- Existing short idle/scroll/tabs/settings/card/field scenarios. Map preview and photo viewer are optional but marked unavailable if exact routes cannot be validated. Future phase2/3 must expand them with precise sheet/gesture tests and real browser/phone manual validation.
- Acceptance compares paired sample medians per valid active scenario. +10% cap on CPU/frame proxies vs 6.2.0, idle draw frames must remain zero in stable scene. Record missing scenarios or uncertainty explicitly. No dynamic test writes; unforeseen POST fails the run. Real iPhone Safari/PWA, thermal and 60fps are owner-manual checks, never inferred here.

Run workflow on dedicated branch only. Results are a research artifact, not product release. Local cloud lacked installed Chromium and public Playwright browser CDN returned HTTP403; no bypass/retry. Research runner uses preinstalled Chrome.
