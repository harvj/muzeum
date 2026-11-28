# Muzeum v0.8.8-rc.1 performance and investigation evidence

Candidate `d87a39a7e1459f399300fe7eccbf90dfdc336dc8`, measured against sealed v0.8.7 `d66c3730991436c560a52d4f65865b236d54a691`.

## Production investigation audit

| Case | Retained job | Provider calls | Queue executions | Outcome |
| --- | ---: | ---: | ---: | --- |
| Crash | 227 | 32 | 32 | Imported |
| Heartland | 213 | 13 | 14 | Imported after two counted retries |
| HOT TO GO! | 246 | 32 | 2 | Request limit reached |
| HOT TO GO! follow-up | 247 | 3 | 1 | Incomplete |

Crash assessment 321 referenced 34 calls or reuses across 31 distinct request keys. HOT TO GO! assessment 338 referenced 33 across 31 keys. Those references include cache reuse, so they cannot establish duplicate HTTP calls. Retained data do not supply complete HTTP status denominators, request start times across workers, or historical phase budgets. Several retained assessments record provider unavailability. Queue executions include provider deferrals.

The database already coordinated pacing through one provider row. The candidate spaces MusicBrainz starts by at least 1.1 seconds in that path, preserves global Retry-After cooldowns, and adds jitter to queued retries. Shared cache projections use a one-day lifetime for successful results and 15 minutes for 404s. Transient failures are retried or reported as incomplete and are never cached as absent. A per-key PostgreSQL advisory lock defers simultaneous fetches without holding a database transaction over network I/O. Research diagnostics retain requests made and reused, provider errors, deferrals, and pacing waits by phase.

Complete original-release research precedes supplementary editions. Optional lookups stop after five uncached editions per group or the first provider interruption. Checked original editions and publication findings survive an interrupted optional phase, and a subsequent refresh can use those retained sources.

| Cold publication replay | v0.8.7 calls | Candidate calls | Verified original groups |
| --- | ---: | ---: | ---: |
| Crash | 24 | 22 | 1 |
| Heartland | 5 | 5 | 1 |
| HOT TO GO! | 24 | 24 | 2 |

Cold replays use the same checked source set for both versions. They exclude discovery, network throttling, and cache hits. A separate disposable test verified that two jobs requesting an identical public projection generate one outbound request. The second job reuses the checked projection and consumes zero requests. Concurrent same-key work is covered with two PostgreSQL connections.

## Browser method

Shared Chromium used the same production-derived disposable fixtures and native Auth for both sealed versions. Each surface was visited three times per viewport. The first visit and warmed revisits are recorded separately in each JSON file. Playwright routing disables the browser HTTP cache. These are local-network application measurements with disposable data. Chromium visited production in a GET/HEAD-only context and verified the public surface and private-route boundaries. Production authenticated timings and remote Site Art asset durations were outside the disposable run; no logged-in production session was used.

- [Protected PR](https://github.com/harvj/muzeum/pull/58)
- [Exact-SHA CI](https://github.com/harvj/muzeum/actions/runs/46202566455)
- [Disposable Linux deployment and recovery](https://github.com/harvj/muzeum/actions/runs/46202568854)

## Measurements in milliseconds

Each page cell gives median / slowest time to visible content. The raw records also contain the first observed enabled control, TTFB, DOM content loaded, LCP, resource durations and long tasks.

| Surface | Desktop v0.8.7 | Desktop candidate | Mobile v0.8.7 | Mobile candidate |
| --- | ---: | ---: | ---: | ---: |
| home | 143 / 440 | 30 / 136 | 46 / 81 | 39 / 42 |
| artist | 45 / 54 | 49 / 51 | 217 / 412 | 52 / 57 |
| release | 60 / 74 | 58 / 62 | 298 / 369 | 65 / 74 |
| recording | 47 / 50 | 50 / 54 | 289 / 445 | 51 / 53 |
| hot-to-go | 101 / 120 | 65 / 71 | 202 / 290 | 73 / 85 |
| heartland | 69 / 78 | 62 / 69 | 194 / 202 | 64 / 68 |
| crash | 830 / 904 | 287 / 288 | 1096 / 1686 | 296 / 313 |
| incomplete | 75 / 131 | 42 / 43 | 190 / 334 | 45 / 48 |

Crash was the slowest surface in baseline samples. Its wait accumulated mostly before the first response byte. Review built and validated the same edition candidates repeatedly both within a single plan and while preparing the chosen plan for display. The candidate reuses the verified bases and the request-local review context while the POST still rebuilds its own authoritative plan. The primary views made no live MusicBrainz calls.

Resolve samples include one interaction per group. Crash and HOT TO GO! admitted a release. The single-observation sample reused the HOT TO GO! recording admitted earlier in the same run.

| Observations | Click to request before → after | Click to feedback before → after | POST before → after | DB transaction before → after | Click to confirmed completion before → after |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 15 → 3 | no pending label → 14 | 169 → 30 | 135 → 23 | 476 → 107 |
| 19 | 18 → 4 | no pending label → 15 | 481 → 238 | 327 → 175 | 1291 → 522 |
| 65 | 5 → 3 | no pending label → 15 | 1003 → 101 | 127 → 37 | 1829 → 182 |

The pending screenshot uses a held disposable browser request to verify keyboard activation, pending state, and the disabled submission control. The measured timing samples send the request immediately. Runtime load and timing vary between runs. The production checks separately protect data, services and authenticated routing.

- [Pending Resolve](resolve-pending.png)
- [Confirmed completion](completed-resolve-65.png)
- [Shared Chromium report](shared-chromium.json)

## Production activation

GitHub deployment 8137438933 succeeded. Production is running
`d87a39a7e1459f399300fe7eccbf90dfdc336dc8` with artifact SHA-256
`2d7717083659bef2513c95d89232a2fac004c5d067e91aa067c542815223b403`.
Protected main at `627d5f306c59fe695a2856585756d44d65b3d5aa` contains that SHA.

Post-activation checks verified the v0.8.8-rc.1 footer, HTTP 200 from
`/up`, Auth discovery, private-route protection, web and Solid Queue
health, neighboring services, unchanged production data fingerprints,
and the retained v0.8.7 rollback seal. Crash, Heartland, and HOT TO GO!
kept their existing recording assignments. Authenticated browser acceptance
and Resolve timing used sealed disposable catalogs. Production browser
checks were read-only and anonymous.
