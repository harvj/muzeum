# Muzeum v0.9.2-rc.1 Plays navigation

Plays follows the heading-free catalog index layout. Date selection anchors a multi-day chronological listing. Previous and next links seek matching plays across gaps using the same search and resolution filters as the listing. The browser's IANA timezone supplies local calendar boundaries, including daylight-saving changes.

The single All/Unresolved button stores the preference for the signed-in session. Its text, checkmark and pressed state indicate when the filter is active. The database applies the existing effective assignment ledger before keyset pagination. Assessments do not affect whether a play appears. Entering Resolution from Plays preserves the current search, date, filter and cursor. Back to Plays uses that context, restores scroll position where possible, and refreshes the list after a decision. An exhausted cursor falls back to its historical date.

## Query evidence

PostgreSQL EXPLAIN ANALYZE ran three uncached executions per query against 293,000 generated plays and an existing effective assignment in a disposable database. These are database execution timings, separate from browser and request latency.

| Query | Median | Slowest |
| --- | ---: | ---: |
| Latest, All | 0.048 ms | 0.328 ms |
| Latest, Unresolved | 0.194 ms | 0.326 ms |
| Previous matching day, Unresolved | 0.096 ms | 0.119 ms |
| Dated sparse substring search, Unresolved | 441.463 ms | 471.298 ms |

The common chronology queries used existing chronological indexes and fetched one day boundary or one page plus one play. The sparse substring case scanned the archive before returning 45 matches. No schema or index change was introduced. See [reproduction script](archive-query-plan.rb) and [plans](archive-query-plans.json).

## Qualification

- [Exact-SHA CI](https://github.com/harvj/muzeum/actions/runs/46354813189)
- [Protected integration](https://github.com/harvj/muzeum/pull/81)
- [Disposable deployment and v0.9.1 rollback](https://github.com/harvj/muzeum/actions/runs/46354847019)

The authenticated Chromium suite passed on desktop and mobile. Its Plays checks cover the remembered toggle, date and search context, return from Resolution, keyboard and touch play removal, and horizontal overflow. Production verified the candidate footer, health, Auth discovery, Solid Queue, unchanged source and catalog fingerprints, and unchanged neighboring process identities. Published v0.9.1 remains verified for rollback.
