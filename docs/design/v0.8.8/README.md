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
