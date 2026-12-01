# v0.9.4-rc.3 Plays qualification

Commit `27a8fdf8d28abb272b76ebedcd458f670c357825`. [Protected review](https://github.com/harvj/muzeum/pull/86), [exact release CI](https://github.com/harvj/muzeum/actions/runs/46566693893), [PR CI](https://github.com/harvj/muzeum/actions/runs/46566699751), and [disposable deployment and recovery](https://github.com/harvj/muzeum/actions/runs/46566903532).

## Root cause

Song attribution introduced two null checks against the effective resolution join. PostgreSQL estimated them independently and expected seven matching rows, even though a recording ID and a Song-only ID are mutually exclusive. On production data, the optimizer chose a sequential scan, evaluated the lateral resolver 293,288 times, and sorted for the first 51 results. Production logged slow Unresolved responses with 10 SQL queries and 4.4–6.3 seconds in Active Record. That was query cost within a fixed query count.

One combined null test preserves effective recording and Song-only semantics and returns the optimizer to the chronological index. The read-only production plan read 403 plays to find the first 51 Unresolved plays, matching the v0.9.3 query shape. EXPLAIN execution was 85.0 ms for v0.9.3 logic, 4,104.2 ms for rc.2, and 77.6 ms for rc.3 logic. The previous-day probe was 0.23 ms, 688.69 ms, and 0.23 ms. JIT was enabled. These are individual same-database plan probes, separate from the repeated application measurements. [Production timing samples](production-rails.txt) · [v0.9.3 plan](production-plan-v093.txt) · [rc.2 plan](production-plan-rc2.txt) · [rc.3 plan](production-plan-coalesce.txt)

## Authenticated benchmark

Four exact release trees served localhost HTTP using the same disposable 293,288-play archive, 236 assignment decisions, and a fixture Auth session. Each route was run five times. The first observation is the first request for that scenario. Only Latest All follows an app boot, and shared database/OS caches were left intact. The other four samples supply the warm median. SQL wall time comes from Rails SQL events. Other app time is controller elapsed time minus SQL and rendering, floored at zero. Allocations are measured on the action event. The return scenario replays the actual redirect parameters. Shared Chromium independently exercises the confirmation and redirect round trip.

[Comparative timings and SQL counts](performance-summary.tsv) include SQL wall time, rendering, remaining app processing, allocations, and end-to-end latency. Broad Unresolved substring search remains a preexisting roughly 1.55-second case on this generated fixture. In the back-to-back baseline and corrected run, its warm SQL time was 1,536.3 ms on both. No search index changes were needed for this regression.

[Query scaling](query-budget.tsv) measures page, previous-day probe, and page-scoped catalog hydration. Counts hold at five for All and two for Unresolved across page sizes of 25, 50, and 100 and archive scopes of 2,933 and 293,288.

[Shared Chromium](native-auth.json) confirms the unchanged Plays controls and consecutive resolution return. [Song and recording workflow](matrix.json) confirms individual overrides, Song-only attribution, and statistical reconciliation. [Desktop Plays](desktop-plays-date-and-unresolved.png) · [Mobile Plays](mobile-plays-date-and-unresolved.png)

## Production

Deployment 8185247686 succeeded. The release commit is an ancestor of protected main at `af2dacf49da5c19bbb5b1ef77424655c7fc42ef9`. The [live artifact](production-artifact.json) matches the staged seal and the [v0.9.4-rc.2 rollback artifact](rollback-artifact.json) was reverified. [Signed Shell](signed-preflight.txt) passed on the running commit.

[Production acceptance](production-acceptance.txt) verified the rc.3 footer, HTTP 200 health, Auth discovery and private-route protection, and active Muzeum web and Solid Queue. Existing observations, memberships, decisions and listener preferences matched their pre-activation fingerprints. Neighboring service process identities were unchanged. No migration was required. A [post-activation read-only plan](post-activation-unresolved-plan.txt) confirmed the indexed 403-row probe at 77.5 ms. Production timings are database diagnostic results. Application HTTP comparisons use the authenticated disposable fixture.
