# Muzeum v0.8.7-rc.6

Candidate `f16917b2a6e47a1c5ade042a238bb1024a3af44c`.

Replaying the retained HOT TO GO! production assessment 339 through rc.5 and rc.6 produced the following album choices for the studio recording.

| Program | rc.5 choices | rc.6 choices | Checked sources |
| --- | ---: | ---: | ---: |
| Standard, 14 tracks | 2 | 1 | 15 |
| Clean, 14 tracks | 1 | 1 | 2 |

Six sources divide the standard sequence 10+4 and nine store all 14 tracks together. The recording MBIDs and order match exactly. Pink Pony Club moves from MusicBrainz medium 2, track 1 to Muzeum track 11 in both layouts. The source coordinates and every supporting edition remain inspectable. The clean sequence differs at Femininomenon (1), Red Wine Supernova (2), Casual (5), and Naked in Manhattan (12). The separately researched Atmos recordings and the later 22-track program remain independently identifiable.

Production had two saved configuration snapshots and one listener preference decision. Both snapshots were single-medium programs with distinct sequences. The correction interprets existing snapshots in place. It requires no migration or historical rewrite.

## Qualification

- [Protected PR](https://github.com/harvj/muzeum/pull/55)
- [Exact-SHA CI](https://github.com/harvj/muzeum/actions/runs/46191287289)
- [Disposable Linux deployment and recovery](https://github.com/harvj/muzeum/actions/runs/46191289154)
- [Shared Chromium results](shared-chromium.json)
- Configuration comparison [desktop](desktop-midwest-princess-configurations.png) and [mobile](mobile-midwest-princess-configurations.png)
- Pink Pony Club at track 11 [desktop](desktop-midwest-princess-track-11.png) and [mobile](mobile-midwest-princess-track-11.png)

The full local Rails and Chromium suite passed all 427 examples. Shared Chromium passed all 13 checks against the sealed disposable build using disposable native Auth.

## Production review

Guarded deployment 8136044297 succeeded and the footer reports v0.8.7-rc.6. The exact source SHA is an ancestor of protected main `6718a50862a193fe0c7f7852c98a494679080e0a`. Both hosted retries passed on the same SHA after intermittent ChromeDriver stale-node errors. Signed Shell v2.0.0 preflight passed.

Web, Solid Queue, Auth discovery and private-route protection passed. No migrations were required. Neighboring service identities, catalog, observations, and preference fingerprints matched. All 65 HOT TO GO! observations remained unresolved, and the existing 19 Crash and four Heartland assignments remained intact. The retained rc.5 seal verified. Production checks were read-only. Authenticated visual verification used the disposable catalog and native Auth.

- [Production artifact](production-artifact.json)
- [Live owner review](https://muzeum.fm/resolution/293212)
