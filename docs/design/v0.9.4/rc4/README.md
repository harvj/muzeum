# v0.9.4-rc.4 recording-first Play attribution

Candidate `612b751d6edbe9ac6ccaaab9cca2ec7e4be34d1c`. [Protected review](https://github.com/harvj/muzeum/pull/87), [exact release CI](https://github.com/harvj/muzeum/actions/runs/46572129035), [PR CI](https://github.com/harvj/muzeum/actions/runs/46572135062) and [sealed disposable deployment and rollback](https://github.com/harvj/muzeum/actions/runs/46572132294).

## Workflow

The Play page shows the Song, artist, local listening date and time, current effective recording, and direct choices from verified canonical recordings in the Song. Each recording’s supporting publication has an explicit Published label. Recording duration and retained performance descriptors are separate evidence. Source observation and decision history remain available as disclosures. Investigate another recording links to the existing Resolution evidence workflow.

The exact candidate supports two ordinary resolutions of Vampire in the controlled evidence replay. The Dangerous Drug confirmation establishes a Song. The Games People Play confirmation offers that existing Song for explicit acceptance. Each recording remains a distinct canonical identity, and both appear in the direct Play picker. The Games People Play fixture uses the directly checked edition and a controlled release-group date. The detailed live provider release-group lookup was previously incomplete. The direct workflow also verifies one eligible recording, two live performances, Recording unspecified, return to inheritance, and a legacy recording without a Song.

The Canonical in Muzeum panel now orders Artist, Song, Recording and Release. Established Songs have the existing green check and entity link. A proposed relationship is labeled as awaiting confirmation. Recording duration and retained disambiguation are shown where available. Release dates retain the existing presentation.

## Statistics and preservation

The [Recording-first principle](https://github.com/harvj/muzeum/blob/612b751d6edbe9ac6ccaaab9cca2ec7e4be34d1c/docs/domain/principles.md#recording-first-listening) and [listening statistics contract](https://github.com/harvj/muzeum/blob/612b751d6edbe9ac6ccaaab9cca2ec7e4be34d1c/docs/domain/listening-statistics.md#song-listening-history) govern the release. Recording totals begin at one play each in the two-version replay. Changing one play transfers its recording credit, while the Song total remains two. The regression verifies the other play remains assigned and no provider import is requested by the individual change. The existing Plays index, release membership, and artist/ranking implementations have no changes in this release. No schema migration is required.

[Play and panel replay](play-and-panel.json) and [ordinary native Auth flow](native-auth.json) passed against the exact commit. Screenshots were taken with Chromium color-scheme emulation using disposable Auth. The bright mask obscures its account label.

| Surface | Desktop | Mobile |
| --- | --- | --- |
| Direct Play attribution | [Light](vampire-direct-play-desktop-light.png) · [Dark](vampire-direct-play-desktop-dark.png) | [Light](vampire-direct-play-mobile-light.png) · [Dark](vampire-direct-play-mobile-dark.png) |
| Canonical panel | [Light](canonical-panel-desktop-light.png) · [Dark](canonical-panel-desktop-dark.png) | [Light](canonical-panel-mobile-light.png) · [Dark](canonical-panel-mobile-dark.png) |

## Production

Deployment 8185959721 reported success and the candidate is an ancestor of protected main at `f5dc8af8ab2c866c09bed36bbde7eda3ca98c1f3`. The [running seal](muzeum-artifact.json) matches the staged artifact. [Production acceptance](acceptance.txt) verified HTTP 200 health, the rc.4 footer, Auth discovery, private-route protection, active Muzeum web and Solid Queue, and the [retained rc.3 rollback seal](rollback-artifact.json). Existing observations, catalog, decisions, preferences and Song tables matched their pre-activation fingerprints. Neighboring processes, including Continuum Engine, were unchanged. The protected workflow reported no schema migration. [Signed Shell receipt](signed-preflight.txt)

The before and after case readbacks match for Vampire. Its 77 plays already inherited a single canonical recording before activation, and production has no associated Song. The recording assignments were preserved. The two-recording workflow and screenshots use disposable data.
