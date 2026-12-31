# Preliminary motion phase 1 — exact candidate 93f0ebb (not final)

Research run [52957693445](https://github.com/steria-team/steria-ui/actions/runs/52957693445) paired 6.2.0 and PR93 7.0.0, exact candidate `93f0ebb6d724e3078cb9b3f47d4846dccec14a77`, web artifact `18327570090` SHA-256 `a0b3e97c70d09c912fe393bcf70288db4b9e9fed7c030a9edb9022d203838c0d`. Candidate was subsequently superseded; do not represent this as final acceptance.
Four samples 6.2→7.0→7.0→6.2, one runner, same fixture/harness. No unlisted external reads or attempted writes. Run failed strict route validation on two later card-navigation samples: one baseline known-card target offscreen and one candidate home heading return timeout. These failures are test route invalidation, not proof of a product regression; no broader scene acceptance.

| Сцена | Renderer 6.2 | Renderer 7.0 | Δ | GPU proxy 6.2 | GPU proxy 7.0 | Δ | Результат |
|---|---:|---:|---:|---:|---:|---:|---|
| idle home | — | — | — | — | — | — | Stable zero draws in four samples |
| scroll home | 24.7 [21.6–27.8] | 21.7 [21.6–21.8] | -12.0% | 608.4 [573.8–642.9] | 603.6 [585.9–621.3] | -0.8% | Inconclusive noise |
| switch tabs | 29.1 [27.6–30.7] | 39.3 [38.7–40.0] | 35.0% | 613.8 [602.1–625.6] | 678.8 [672.0–685.7] | 10.6% | Over +10% proxy |
| scroll settings | 15.1 [14.9–15.4] | 14.9 [14.1–15.8] | -1.4% | 588.8 [586.2–591.5] | 641.9 [595.5–688.2] | 9.0% | Within proxy medians |
| open and close house | 35.3 [35.3–35.3] | 34.6 [34.6–34.6] | — | 902.6 [902.6–902.6] | 879.1 [879.1–879.1] | — | Not verified: incomplete pair |
| scroll house | 17.4 [17.4–17.4] | 13.9 [13.9–13.9] | — | 683.1 [683.1–683.1] | 671.5 [671.5–671.5] | — | Not verified: incomplete pair |
| idle house | — | — | — | — | — | — | Not verified: incomplete pair |
| photo viewer | 30.0 [30.0–30.0] | 16.7 [16.7–16.7] | — | 685.6 [685.6–685.6] | 624.4 [624.4–624.4] | — | Not verified: incomplete pair |
| map sheet | 41.7 [41.7–41.7] | 20.0 [20.0–20.0] | — | 913.3 [913.3–913.3] | 690.0 [690.0–690.0] | — | Not verified: incomplete pair |
| search field focused | 22.5 [22.5–22.5] | 33.8 [33.8–33.8] | — | 558.8 [558.8–558.8] | 561.3 [561.3–561.3] | — | Not verified: incomplete pair |

**Meaningful stable tab result:** renderer median 29.13→39.34 ms/draw-task (+35.0%), GPU-process CPU 613.83→678.84 (+10.6%), combined 642.95→718.17 (+11.7%). Combined spread baseline 3.2%, candidate 1.7%. Six actual validated tab pointerdowns/first-draw samples each. Draw groups fell 44→30 (−31.8%), total combined process CPU over the six transitions fell 28,300→21,545 ms (−23.9%), wall 7.65→6.05 s (−20.9%), CPU/s −3.8%. This is a real tradeoff in the emulated draw-task denominator; do not extend animations to generate more frames. Explicit per-draw proxy target is **not passed**. Actual display presentation, physical GPU, 60fps and thermals remain unmeasured.
Hypotheses for targeted investigation: new immediate per-tab press feedback/scale and per-tab icon/text tints overlap shell crossfade and backdrop blur; shorter transitions concentrate work in the expensive part. A stable shell paint/build count may distinguish avoidable work. No trace localization by process counters alone.

Next exact revised artifact: targeted paired phase-1 idle/home/tabs/settings plus safe card press-cancel and rapid search/settings tab taps; no phase2/3 acceptance claimed.
