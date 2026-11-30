# v0.9.0-rc.2 release lookup recovery

Production assessment IDs 476–480 for Pigs, November 30, 2026 UTC. Recording search succeeded once at 00:13:08 and returned recording `01b878bb-030b-452d-bda1-fe190f00ef0d` (2:51) and album group `763b913e-e9b1-3a58-9725-291239e88d79`. The later attempts used the cached recording search. A text release search was unnecessary because the result included direct edition references. The 19-track 2021 edition `126d0d69-9500-483b-bdaf-71f0114ecca8` returned 503 twice, then 200 and was cached. The next direct lookup, for the year-only `1a87a750-7f3f-42f4-bb19-749bb0c27111` edition, returned 503 three times. It terminated discovery before the cached 2021 tracklist could be retained in the assessment, and before an alternate original edition could be checked.

The replay retains the exact observed studio candidate and its publication references. It uses a real MusicBrainz response from official 1991-08-13 edition `5f46a6e4-176a-425b-9981-96348358329f`. That one edition supplies all 16 tracks. Track 1 has the exact studio recording MBID. The year-only lookup that failed no longer outranks this reference in recovery. A controlled 503 on supplemental recording verification leaves the original proposal available and research incomplete.

Recovery uses recent interrupted assessments with a direct-release failure. It keeps the normal ranking for fresh research and version-labelled observations. It accepts only complete original programs under the existing construction checks and only associates an exact slot during the outage fallback. The operator still confirms admission. Generic release search is available when direct references are missing.

## Qualification

- Candidate `5fc72180b4a47ee58563c1b320dc27675a542b57`
- [Exact-SHA CI](https://github.com/harvj/muzeum/actions/runs/46329053435)
- [Disposable Linux deployment and rollback](https://github.com/harvj/muzeum/actions/runs/46329055965)
- [Protected PR](https://github.com/harvj/muzeum/pull/75)
- [Authenticated Pigs desktop and mobile states](chromium/pigs-states.json)
- [Shared authenticated workflows including Iron Man](chromium/native-auth.json)

The focused Chromium probe uses disposable seed records with distinct claims. It checks a complete 16-track original with track 1 highlighted, a retained candidate with incomplete release verification, and a failed required direct lookup with the edition endpoint and a release-specific retry action. The Rails regression exercises source lookup behavior. Production was inspected read-only.

Production activation and read-only verification passed. The candidate is available for owner review. The Pigs investigation was replayed in a disposable environment.
