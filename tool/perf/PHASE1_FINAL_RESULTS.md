# Final targeted phase 1 measurements — 2026-12-31

Protocol: [PHASE1_FINAL_PROTOCOL.md](PHASE1_FINAL_PROTOCOL.md). Exact 6.2.0 a7f3f19e… vs 7.0.0 376369774567c4d61ee9d1b5d1689e6acb6a9a77. Candidate full PR CI 52959219085 green (all 4 shards, analysis/build and aggregate). Research ABBA commit 77af0969b3e692e1b74e0626599a6f7dd66840bf; run [52959545435](https://github.com/steria-team/steria-ui/actions/runs/52959545435) green. Result artifact 18327492242, sha256 82301d859a79d8bab6e6a7dd90f6661d12dcf5ac1461b4b81cf9ec6c11bd92df (includes raw JSON, screenshots and two separate compressed traces). Artifact source ZIP hashes verified by CI. Same runner, ABBA order, all four synthetic owner sessions authenticated, required scenarios executed, no errors, zero blocked unlisted requests, zero mutations. All four idle home windows had zero draw groups. Fixtures synthetic; no live calls or private user data.

| Scenario | Renderer process CPU/draw group | GPU process CPU/draw group | Combined CPU/draw group | Verdict |
|---|---:|---:|---:|---|
| Scroll home | −3.4% | +0.0% | −0.1% | Both adjacent pairs within +10% proxies |
| Six tab switches | +17.5% | −11.3% | −10.1% | Inconclusive/noisy renderer (baseline spread18.8%); no strict per-component pass |
| Scroll settings | +16.8% | −2.2% | −1.8% | Renderer exceeds +10% both adjacent pairs; no strict pass |
| Ten card press cancels | undefined | undefined | undefined | Baseline zero draws; new feedback five draw groups each trial |
| Twenty rapid alternating tabs | −17.8% | −23.8% | −23.7% | Both adjacent pairs within +10% proxies |

Median of two samples each. Tabs: baseline renderer38.57/46.56 vs candidate50/50ms per group. Combined1057.43/1011.56 vs910/950.40; 35/32→27/25 draw groups; wall9.93/9.21→6.68/6.52s (−31% median); combined CPU/s +1.2%. First-draw p95 766.1/634.3→283.5/543.7ms, six pointers each. This addresses prefinal combined +11.7% but is not a strict per-component pass.

Settings: renderer19.76/17.61→23.41/20.23ms, +18.5/+14.9 adjacent pairs, spread below15%; combined972.20/998.91→994.55/940.93. 41/46→44/43 draw groups, wall10.47/12.04→11.69/11.07s, combined CPU/s −3.0%. Settings content evolved since historical release; these are whole-scene costs, not an isolated measurement of the added press/motion code.

Rapid switches: 39/39→40/40 draw groups, wall14.84/13.21→10.75/10.89s; twenty pointerdowns and pointer samples in each run, first-draw p95 591/626.3→436/497.4ms. Card press-cancel: ten pointerdowns each, zero baseline draws versus five candidate draws each; candidate five observed samples p95 307.8/305ms, baseline no p95. New feedback has measurable extra work; cannot establish its per-frame relative ratio or individual visible feedback for every tap.

Separate untimed bounded trace (six tab switches each, no tracing in measured windows). Baseline 29,558 vs candidate21,576 events, neither truncated; FireAnimationFrame39→27, DrawFrame39→27, SkiaOutputSurfaceImplOnGpu::SwapBuffers39→26, Paint50→52, RasterTask67→72. FireAnimationFrame traced duration sum3.859→0.628s; GPU-process SwapBuffers traced duration sum8.426→5.541s. These are nested trace event durations, NOT hardware GPU time or sum-total CPU.

Global ≤10% criterion is not established. Headless software SwiftShader draw-task groups and process CPU are proxies; the raw interval and pointer timestamps are not physical iPhone presentation FPS or input-to-visible-pixel latency. No claim of ≤100ms, 60fps, thermals or map/sheet/photo phase2/3 acceptance. Real device checks remain outstanding. 
