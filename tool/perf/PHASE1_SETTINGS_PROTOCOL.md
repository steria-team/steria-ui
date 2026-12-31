# Phase 1 narrow settings verification (research only)

Only the localized sticky-header normalized progress fix changes the product compared with prior phase 1 candidate 3763697; prior final targeted results remain in the separate research branch and are not overwritten.

Exact baseline 6.2.0 a7f3f19e5f9f1000357cb9df3949364ab11190ea artifact18321498630 SHA256 847d686fe077060a22ba1c6dd91069ac1f5248eb37a871bcf926097029135387. Candidate 7.0.0 1974c9a5789602646b15d82345c64e4066d3fd1f exact CI52960836374 (735/735 plus build/analyze/aggregate green), web artifact18328695554 SHA256 374bcb10a0d6614330bff095f017fb11c085abc7c0b68b242d6b4e569f65b2ad.

Same synthetic fixture, one runner, ABBA order, identical preceding home-scroll gestures untimed, timed idle (4s), six tab switches and settings scroll (4 × ±300px touch gestures at x195,y420 speed900). After timed scenes an independent bounded settings scroll Chrome trace for first sample/version only. No real auth, no external site requests, no provider calls, no product changes. Both adjacent ABBA pairs and median must satisfy +10% per renderer and GPU process CPU/draw-group proxies, spread>15% inconclusive, zero denominator unverified. No claim about physical iPhone GPU/CPU/time, thermals or 60fps. Phase2/3 beyond scope.
