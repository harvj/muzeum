# Muzeum v0.8.7-rc.4 admission boundary

Candidate source `c2f5d9cd32425c6999794254b971fa7c2f0bf033`.

## Read-only production audit

The audit found retained source-only recording IDs on Queen of the Clouds (7), Our Love to Admire (24), Songs: Ohia (1), Juju (2), CRASH (4), and Jeopardy (4). The prior shared release-page template could expose those IDs as record titles through the Alternative Edition Evidence list. Saved configuration comparisons also rendered their full source tracks, regardless of admission. The currently preferred Leisure configuration had all 12 source slots represented in the admitted catalog.

Songs: Ohia had 13 admitted base slots. Greenbrier remained checked evidence from the 2004 edition and had no canonical recording or Songs: Ohia membership.

## Changes

Canonical release pages show admitted tracklists and explicitly admitted additional recordings. Preferred configurations preserve dates and the order of admitted tracks. Complete source tracklists and the existing explicit admission operation are now in a separate Resolution evidence view. Canonical totals use the same membership boundary. Listener preferences, configuration snapshots, and observation assignments remain intact.

The shared Chrome scenario checks Songs: Ohia before admission, opens Resolution evidence, admits Greenbrier in the disposable catalog, and persists inclusion and exclusion. The request regression also checks reclassification and confirms Greenbrier stays out of the former canonical release even when the 2004 configuration is preferred. Interpol and Queen of the Clouds exercise the same boundary with different evidence.

- [Protected PR](https://github.com/harvj/muzeum/pull/53)
- [Exact-SHA CI](https://github.com/harvj/muzeum/actions/runs/46173362830)
- [Disposable Linux activation and rollback](https://github.com/harvj/muzeum/actions/runs/46173389720)

## Shared Chromium

The exact sealed candidate passed all 12 authenticated browser steps with disposable native Auth.

- Before admission [desktop](desktop-songs-ohia-before-admission.png) and [mobile](mobile-songs-ohia-before-admission.png)
- After explicit disposable admission [desktop](desktop-greenbrier-membership.png) and [mobile](mobile-greenbrier-membership.png)
- [Shared Chromium report](shared-chromium.json)

## Production review

Protected PR #53 merged after its rerun passed on the exact SHA. Its first run hit an intermittent ChromeDriver stale-node error in the existing Charli case. The guarded deployment completed as `8133589402`, and the public footer reports v0.8.7-rc.4.

Web, Solid Queue, Auth discovery, and private-route denial passed. Neighboring services, schema, catalog, preferences, and observation and decision fingerprints matched before and after activation. Crash retained all 19 resolved observations. Heartland retained the four observations the owner resolved before staging. Songs: Ohia still has 13 admitted base slots and zero Greenbrier admissions. The rc.3 rollback seal verified. Authenticated content is covered by the disposable browser run and remains available for owner review on production.

- [Production artifact identity](production-artifact.json)
- [Live Songs: Ohia release](https://muzeum.fm/releases/11)
- [Live Resolution evidence](https://muzeum.fm/resolution/releases/11/edition-evidence)
