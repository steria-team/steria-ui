# Phase 3 independent browser evidence — pre-final candidate, not acceptance
Exact baseline 6.2.0 a7f3f19e5f9f1000357cb9df3949364ab11190ea, web 18321498630 SHA256 847d686fe077060a22ba1c6dd91069ac1f5248eb37a871bcf926097029135387.
Candidate 7.2.0 ecdbc47dfcd2c72ffba1c234a97a67598b7cbc3e, product CI 52982444373 all green, web 18337830603 SHA256 ba35d6ac89d75f5abcdd87782edb244bb7d991cbd4e67ad30c07125c87e76344. Research only; synthetic owner/auth API, local fixture response bytes, no production requests or provider/mutations.
## Paired ordinary touch path
Run 52983257494, research head d80672312c6bf0379ed6f5b1738686bc94de9fa7; artifact 18336708198 SHA256 aa54bc0749a03df6ec844b69a417c22877858bb8025c7d97f31aeefcd29bec9a. A-B-B-A within one runner. Screenshots all four confirm exact known card → scroll → top → real displayed photo → full fit → double zoom in/out → close viewer → close card. Home/card/viewer idle 0 draw groups. Initial exact suggestion valid, but later cancel/selection test failed on wrong input geometry and text append; not a product defect. No broad rerun of already proven photo.
Median relative cost/group: browser renderer CPU, GPU-process CPU, combined (WebGL draw-task groups, NOT presented hardware frames/GPU utilization).
|Scene|Renderer|GPU process|Combined|A groups|B groups|Whole CPU/s|
|---|---:|---:|---:|---|---|---:|
|Open known card|-6.2%|+1.6%|+1.0%|7/7|8/8|+24.8%|
|Scroll card|+3.4%|-2.0%|-1.9%|35/43|50/47|+6.2%|
|Photo open|-51.4%|-20.5%|-21.5%|4/3|6/6|+39.7%|
|Double zoom in|-24.2%|-0.1%|-1.0%|5/4|4/4|-11.8%|
|Double zoom out|-50.6%|+1.5%|-0.1%|4/5|4/5|-0.4%|
|Viewer close|-33.3%|-11.4%|-11.8%|5/3|8/8|+41.0%|
|Card close|-3.0%|-10.6%|-10.4%|4/5|5/5|+0.5%|
Open card paired components <=10% per-group. Several other low-group scenes are noisy. More animation groups/whole work is not universally better even where ratios fall; close viewer wall +29%; scroll card wall +15%.
Initial search combined -13.5% following card/photo route; not final search comparison.
## Narrow corrected search + candidate-only
Run 52984503051 GREEN, research head f2c69f2149ddd9f6fb93da7448d23cb905595c33. Artifact 18338730288 SHA256 4925e3e280835039a22c817a2ae45fe0984f601869575b30ed1f454540445059.
Exact visible search popup geometry (candidate cancel x325,y478 and row x195,y535; baseline y610/y660); clear existing search before second query. Actual exact result, cancel, reopen and same selected address; one GET per query after ~179–203ms and one exact card GET. Zero unfocused/home draw groups. Focus/caret is ordinary input affordance not idle regression.
Fresh-home focus/suggestion combined A1 566.25 A2 746.25 B1 945 B2 742.86 ms/group: adjacent pairs +66.9%/-0.45%, median +28.6%, spreads A 27.4%/B 24%. Renderer A40/41.25 B51.67/44.29; GPU A526.25/705 B893.33/698.57. Whole combined CPU A4530/5970 B5670/5200 median +3.5%, CPU/s approx +8%; group count A8/8 B6/7. Earlier -13.5% after card/photos contradicts +28.6% on fresh-home separate runner; no stable claim.
Cancel combined per-group -16.8% noisy, pairs -31.5%/+4.0%; groups A1/2 B4/4; whole CPU +135.6% (animated transition). Selection combined -8.1% noisy; renderer +9.4%; groups A10/9 B8/9; wall A3.92/3.99s B2.95/3.17s.
## Visual candidate-only findings
- actual same photo hero stretches while held then returns to original card top; sticky title visible after scroll and top restored.
- fullscreen fit; held direct downward drag visibly changes picture scale/position/backdrop; cancellation restores fit, short drag release restores fit, long downward swipe returns exact card; no old-version ratio.
- Explicit classic and beta loaded via exactly one mocked GET each, green/purple synthetic images visibly distinct. Actual photo→classic→photo swipe confirmed no additional drawing GETs. Not a proof of swipe to beta; beta independently displayed by tapping its button.
- **Late fact browser discrepancy, not passed.** Both candidate samples seed genuinely missing purpose, fixture GET releases at move3/7 of physical drag x195,y600→410 (40ms each), screenshot after move7 BEFORE touchEnd, immediately followed by 120ms sleep and endDrag. Both held screenshots already display new «Тестовое назначение» + provenance, while seed lacked it. After idle same positions. Existing architect row appears below inserted purpose; cannot establish anchor stability across different preceding scroll positions. The real browser held-gesture deferral does not match expectation despite green widget tests. See artifact files 7.2.0-{1,2}-new-late-seed-before.png, -new-late-fact-while-scrolling.png, -new-late-fact-after-idle.png. Reported to card/UX/root for narrow correction; no merge or release here.
## Acceptance limits
Headless Chrome SwiftShader, paired relative browser task CPU/draw proxies; no presented frame latency/FPS, physical GPU, thermal, iPhone Safari, whole-app ≤10%, or actual device 60fps claim. Separate timing windows exclude screenshots; screenshots prove visible state not timing. Both runs zero outbound production/paid; all network mocked, zero unexpected mutations. Functional late-fact discrepancy holds pre-final acceptance.
