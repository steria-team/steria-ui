# Phase 1 targeted final acceptance research (not a production branch)

Exact baseline 6.2.0 commit a7f3f19e5f9f1000357cb9df3949364ab11190ea, push run 52945720334, artifact 18321498630; SHA256 847d686fe077060a22ba1c6dd91069ac1f5248eb37a871bcf926097029135387.

Exact candidate 7.0.0 commit 376369774567c4d61ee9d1b5d1689e6acb6a9a77, PR run 52959219085, artifact 18326813637; SHA256 57d76901cc8f80628df94502ff3e0b37cf39c91b77dce6026ddea198aa4eb5d8.

This research-only workflow pairs ABBA on one runner in identical synthetic fixture and viewport, with all non-loopback browser requests intercepted/blocked, no real owner credentials or production data, no mutation allowed. The fixed phase 1 timed subset is idle home, home scroll, six tab switches, settings scroll, ten safe touch/cancel card presses and twenty alternating Search/Settings taps. Separate untimed bounded Chrome diagnostic trace only for the first occurrence per version; never trace timed scenario windows.

Draw-task groups and browser-process CPU are proxies, not presentation FPS, physical device GPU, thermals, or actual phone input latency. Compare both adjacent ABBA pairs and medians; spread >15% is inconclusive, missing or zero denominator unverified. Idle zero draws required in all samples. Phase 2/3 map/card/photo acceptance is outside this targeted subset. No merge/deploy or modifications of ordinary product CI. Refer to historical research branch for the full older baseline and pre-final research branch for superseded candidate results.
