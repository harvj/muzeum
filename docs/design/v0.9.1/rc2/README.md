# Retained recording evidence and availability

Production assessment 491 for observation 293215 (2026-11-30 02:10:03 UTC) has one live provider request and one cached result. The artist-scoped short-title search returned HTTP 503 in 11 ms with Retry-After about one second. The fallback reused the cached literal release query. There was no second recording query, direct recording lookup, or returned candidate. The local disposable and public browser probes operated outside the production evidence store.

Recording `44852825-b0b8-4587-8292-ac226056afb4` was absent from the production canonical catalog and request cache at audit time. It was present as a search result in production assessment 296 for the exact same observation claims, retrieved November 27 at 04:56:48 UTC. The successful short-title query, primary artist ID, original projection digest and source associations survived. The refresh only sought retained candidates for interrupted release lookup and skipped this earlier assessment.

The workspace now uses a provenance-backed contextual recording lead from the same claims group for direct MusicBrainz verification. Title and primary artist are rechecked before reuse. The lead is evidence for review and does not establish canonical identity or membership. A failed direct lookup retains the lead and reports the provider failure. The check follows existing budgets and pacing.

MusicBrainz official single edition `ac8f8f9f-1987-4f07-ae47-0d955422afb2`, dated 2026-11-10, returned a complete one-track playlist containing that exact recording. The later soundtrack albums also reference it. The check uses MusicBrainz IDs and release relationships independently of the reported Last.fm album title. Muzeum's current collection validator accepts releases with no secondary types and a narrow first-publication exception for qualifying compilations. MusicBrainz's Soundtrack tag therefore excludes even this standalone Single. This candidate preserves that boundary.

The scheduled off-host backup began at 02:06:00 UTC. Its writer-consistency pause stopped Muzeum web and worker from 02:06:06 through 02:09:17 UTC, after the candidate had already started at 02:04:44 UTC. The backup reported success at 02:09:49 UTC. Caddy and PostgreSQL were active during the recovery check, the production preflight passed, and Solid Queue processed jobs after recovery. Public homepage and health endpoint both returned 200 at 02:10 UTC. There is direct evidence of the service pause, with no captured public response during it. The later MusicBrainz 503 affected discovery rather than site availability. No infrastructure changes are included.

## Verification

- Disposable Rails regression covers archived search evidence, direct-lookup 503, retry without another recording search, immutable observation metadata, and verified MusicBrainz recording with an ineligible Soundtrack classification.
- Authenticated desktop and mobile Chromium exercised the contextual-title candidate and provider-blocked states under disposable native Auth. The Rails processor regression separately exercises the archived-evidence reuse path.
- [Exact-SHA CI](https://github.com/harvj/muzeum/actions/runs/46340336535)
- [Protected integration](https://github.com/harvj/muzeum/pull/78)
- [Disposable deployment and rollback rehearsal](https://github.com/harvj/muzeum/actions/runs/46340344127)
