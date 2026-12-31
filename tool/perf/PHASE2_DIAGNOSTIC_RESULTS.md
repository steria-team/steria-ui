# Phase 2 physical tap diagnostic result (not production)

Exact diagnostic head720d70961dd73a1cf7cc1da9f259d95ca8b060fb CI52968987096 green; this build has temporary STERIA_MAP_DIAG logs and must never be released. One approved synthetic-only smoke [52969333801](https://github.com/steria-team/steria-ui/actions/runs/52969333801) research commit1778066a44d329f8b71df1d2eb80808565bfcdc3; artifact18331109412 SHA2565aa74ed1f7d5f1adefdfc609fc589d47fef67bed85677f408d0fc4aaf8171165. Strict failure is the expected physical reselect reproduction, not a benchmark result. Exact same visible named synthetic polygon as previous blocker.

First DOM pointer down/up (194.5,421.5), pointer5; Flutter semantic button event path. Source diagnostic:
```
STERIA_MAP_DIAG layer onTap hits=1
STERIA_MAP_DIAG tapMap showing=false filtered=1 hits=1
STERIA_MAP_DIAG best=1
STERIA_MAP_DIAG select showing=false mounted=true current=true
STERIA_MAP_DIAG select found=true valid=true
STERIA_MAP_DIAG clear detent=SteriaSheetDetent.closed
```
Actual close touch(357,408), pointer6. Camera recentered from bbox30.29772,59.92502,30.31446,59.94317 to bbox30.29772,59.92165,30.31446,59.93979 at zoom15. Visible unique contour bounds101,223,288,358, 912 teal pixels below status pane. Second DOM pointer down/up (194.5,290.5), pointer7, same FLT-SEMANTICS role button path. Source diagnostic only:
```
STERIA_MAP_DIAG layer onTap hits=null
```
No MapOptions onTap fallback, no _tapMap or _select. Therefore physical event reaches polygon layer child recognizer but nullable LayerHitNotifier yields null and child drops tap. The failure is not an invisible target or sheet swallowing event. Exact underlying reason why notifier becomes null on web camera recenter remains for product fix; route should not rely solely on stale/nullable notifier, use current actual event coordinate and canonical exact polygon/hole/ambiguity selection. Preserve one action (not duplicate dispatch).

Two viewport GETs (first zoom and selection recenter), zero detail GETs, zero mutations, no unlisted requests. Initial idle map zero. UX/root received direct evidence. No rerun until actual product fix and diagnostic prefix removed. No release, no physical latency/FPS or CPU comparison claim.
