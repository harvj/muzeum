# Muzeum v0.9.3-rc.1 contextual review

The candidate uses complete, official edition tracklists and exact recording IDs. It separates title and artist support, edition context, mastering descriptors, and contrary version evidence. It reuses eligible programs from assessments for other surfaces on the same verified release group. Decisions remain specific to the listener and surface.

| Case | Published v0.9.2 primary order | Candidate primary choice | Other retained evidence |
| --- | --- | --- | --- |
| 293146, She's So High, 20 plays | 4:47, 3:50, 4:46 | 4:46, track 1 | Disputed US 4:47 and other checked appearances |
| 293138, High Cool, 9 plays | 3:17, 3:37, Music video | 3:37, track 10 | Disputed US 3:17 at track 8 and the live Kilburn video |

The production v0.9.2 investigations made four and two discovery requests respectively. The controlled browser replay made zero provider requests in both cases with complete retained review evidence available. The scenarios start from different evidence inventories, so this is a demonstration of retained-evidence reuse rather than a production latency comparison. Last.fm did not supply playback duration. The UI uses MusicBrainz recording durations and keeps checked slot durations in provenance.

The baseline and candidate folders contain shared Chromium captures for desktop and mobile in both themes. The screenshot comparison confirmed the existing selection controls, status layout and release previews. In Crash, contextual ordering moved one weaker row under More recording choices and brought the existing release preview slightly higher. Interpol’s recording-alternative and the release-backed HOT TO GO! fixture were pixel-identical. Birthday and the generic ambiguous and incomplete views had small assessment timestamp or version-footer differences.

- [Exact release-branch CI](https://github.com/harvj/muzeum/actions/runs/46365863859)
- [Protected PR](https://github.com/harvj/muzeum/pull/83)
- [Disposable deployment and v0.9.2 rollback](https://github.com/harvj/muzeum/actions/runs/46366044147)
- [Before-and-after screenshot comparisons](comparisons)
- [Offline replay evidence](retained-evidence-replay.txt)

Production staging detected three independently submitted listener decisions and their metadata revisions. Read-only checks verified that the earlier decision and revision rows remained byte-for-byte unchanged and confirmed the new activity before activation. Both Leisure surfaces remained unresolved after deployment.

- [Production health, artifact and rollback verification](production-verification.txt)
- [Signed Application Shell preflight](signed-preflight.txt)
