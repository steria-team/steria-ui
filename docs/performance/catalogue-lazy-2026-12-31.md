# Lazy catalogue: reproducible synthetic comparison

31 December 2026. This measures **initial viewport work**, not total work after scrolling, wall-clock latency or FPS.

- Baseline: unchanged production UI 6.2.0, a7f3f19e5f9f1000357cb9df3949364ab11190ea, with one test-only commit 0e902415d5eb332887fc67677bddc5ae23b33a77 ([PR #89, closed without merge](https://github.com/steria-team/steria-ui/pull/89), [CI 52949443459 / benchmark shard](https://github.com/steria-team/steria-ui/actions/runs/52949443459/job/163935127141)).
- Lazy implementation checkpoint: 8062210ded37d8e851e39464a2602890e16fccd9 ([PR #88](https://github.com/steria-team/steria-ui/pull/88), [CI 52949404220 / benchmark shard](https://github.com/steria-team/steria-ui/actions/runs/52949404220/job/163934994917)). Both exact runs: four test shards, aggregate and analyzer/web build green; PR deploy skipped.
- The same actual application home and owner-gate test harness, 390×844 Glass and 320×844 Classic, animations disabled, isolated MockClient, mock verified owner session, 20/100/500 exact ordinary Moscow rows each with one synthetic published photo. Zero curated additions; separate tests exercise curated ordering, cap and fallback. The mock intentionally returns the whole synthetic loaded set in one response to isolate rendering, not production pagination performance. Images are a tiny local PNG; no remote photo or provider reads.
- Wait for first row; eight fixed 100 ms widget pumps, precache newly mounted owner-image keys, final 100 ms pump. Count actual mounted row keys, authenticated photo GETs, distinct mounted image providers, live/keep-alive decoded cache keys and feed GETs; assert no photo-error label and no entry/research POST. Same protocol before and after. Mock decoding is not full-resolution device decoding; extra GETs vs final mounted keys are visible in the results and not hidden.

| Design | Loaded rows | Before mounted / photo GET / decoded | After mounted / photo GET / decoded | Feed GET both |
| --- | ---: | ---: | ---: | ---: |
| Glass | 20 | 20 / 20 / 20 | 2 / 3 / 2 | 1 |
| Glass | 100 | 100 / 100 / 100 | 2 / 3 / 2 | 1 |
| Glass | 500 | 500 / 500 / 500 | 2 / 3 / 2 | 1 |
| Classic | 20 | 20 / 20 / 20 | 1 / 2 / 1 | 1 |
| Classic | 100 | 100 / 100 / 100 | 1 / 2 / 1 | 1 |
| Classic | 500 | 500 / 500 / 500 | 1 / 2 / 1 | 1 |

Unique mounted keys exactly matched decoded keys in every case. The 500-row initial photo GET reduction is 99.4% Glass and 99.6% Classic. Scrolling naturally creates additional visible/cache-extent rows and corresponding legitimate GETs. This test does not measure frame p95, CPU, browser network latency, or real device FPS; these must be measured in a separate profile-mode browser/device experiment. No live paid, media or provider action was performed.
