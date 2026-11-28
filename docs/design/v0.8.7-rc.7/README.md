# Muzeum v0.8.7-rc.7

Candidate `e54358dad716d623e5baaac7dbbe4e79c1015d8e`.

Resolution previews the complete verified sequence and highlights the exact source recording under review. When a standard configuration contains that recording, it is shown by default. Confirming release admission still requires an explicit choice among alternatives. Both the standard and clean programs remain individually inspectable, with differences marked in their track rows and MusicBrainz edition IDs in expandable evidence.

Authenticated shared Chromium checked the full sequence and exactly one highlight at both widths, with no horizontal overflow.

| Review case | Position | Desktop | Mobile |
| --- | --- | --- | --- |
| HOT TO GO!, standard | 7 of 14 | [Screenshot](desktop-midwest-princess-standard.png) | [Screenshot](mobile-midwest-princess-standard.png) |
| HOT TO GO!, clean | 7 of 14 | [Screenshot](desktop-midwest-princess-clean.png) | [Screenshot](mobile-midwest-princess-clean.png) |
| Heartland | 2 of 11 | [Screenshot](desktop-release-backed-heartland.png) | [Screenshot](mobile-release-backed-heartland.png) |
| Crash | 1 of 12 | [Screenshot](desktop-release-backed-crash.png) | [Screenshot](mobile-release-backed-crash.png) |

Both HOT TO GO! sequences start at 1, end at 14, and show Pink Pony Club at 11. Tracks 1, 2, 5, and 12 have distinct recording IDs and show the corresponding version annotation. The other ten tracks remain in the sequence.

- [Protected PR](https://github.com/harvj/muzeum/pull/56)
- [Exact-SHA CI](https://github.com/harvj/muzeum/actions/runs/46194317228)
- [Disposable Linux deployment and recovery](https://github.com/harvj/muzeum/actions/runs/46194319952)
- [Shared Chromium results](shared-chromium.json)

## Production review

Guarded deployment 8136365263 succeeded. The production footer displays v0.8.7-rc.7. Protected main `4bd855f5f23a61d66a3a0cfc73eb850fd748001c` contains the exact candidate. All 427 local examples passed, exact-SHA hosted CI passed, and signed Shell v2.0.0 preflight passed.

Production verification was read-only. Web, Solid Queue, Auth discovery, private-route protection, and neighboring-service checks passed. No migrations were required. Catalog, preferences, and observation fingerprints matched. All 65 HOT TO GO! observations remain unresolved, and the existing 19 Crash and four Heartland assignments remain in place. The rc.6 rollback seal verified. Final v0.8.7 remains unpublished.

- [Live HOT TO GO! review](https://muzeum.fm/resolution/293212)
- [Production artifact](production-artifact.json)
