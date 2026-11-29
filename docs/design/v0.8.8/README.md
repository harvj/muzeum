# v0.8.8 additional-recording plays bars

The sealed rc.5 before screenshot replays the same synthetic Tithe album
observations used in the exact release candidate browser test. Original and
additional rows use aligned individual Resolved plays cells. Zero-play rows
have no fill. The original application's identity palette supplies the included
color when available. The disposable release has no custom palette.

| Fixture stage | Tithe | Walk ’Em With Grace | Past Is Past | Release plays |
| --- | ---: | ---: | ---: | ---: |
| Both additions excluded | 100% | 100% subdued | 100% subdued | 22 |
| Walk included | 100% | 50% | 100% subdued | 33 |
| Walk and Past included | 73.33% | 36.67% | 100% | 63 |
| Past excluded again | 100% | 50% | 100% subdued | 33 |
| Walk excluded again | 100% | 100% subdued | 100% subdued | 22 |

Neverending has zero plays throughout. Checkbox preferences persisted after
reload. The browser checked the album and additional table column bounds at
desktop and mobile widths in light and dark. The original tracklist and
admission checks continued to pass along with Crash, Heartland and HOT TO GO!.

- [Before, rc.5](desktop-tithe-plays-before.png)
- [After, desktop dark](desktop-tithe-canonical-dark.png)
- [After, desktop light](desktop-tithe-canonical-light.png)
- [After, mobile dark](mobile-tithe-canonical-dark.png)
- [After, mobile light](mobile-tithe-canonical-light.png)
- [After, Walk excluded](mobile-tithe-excluded-bar.png)
- [Protected PR](https://github.com/harvj/muzeum/pull/63)
- [Exact-SHA CI](https://github.com/harvj/muzeum/actions/runs/46225417190)
- [Disposable deployment and rollback](https://github.com/harvj/muzeum/actions/runs/46225418600)

## Published release

GitHub deployment 8140347482 activated the exact source
`342fdba492d9254b8da667f13994cfa61eb88ab4`. Production artifact SHA-256
`c114acf17b0518587215d73e29e9fbe66d85ce7298d63ca74bd602ab5831a3be`
matches the published asset. The stable release tag points to the running
revision and the revision is an ancestor of protected main.

Production smoke checks verified the final v0.8.8 footer, /up, Auth
discovery, route privacy, web, Solid Queue and neighboring services. The
publication receipt changed the footer without changing the artifact,
symlink or service processes. The catalog, observation and listener
preference fingerprints stayed unchanged. The reference release retained
nine Tithe plays, eleven Walk ’Em With Grace plays and the existing excluded
preference for Walk. The sealed rc.5 artifact remains available for rollback.
No migration was required.

- [Published GitHub release](https://github.com/harvj/muzeum/releases/tag/v0.8.8)
