# Additional recording membership review

Candidate `ffdfdcc6a7f4dac5a274ef063e7f25ed1448e3b6` on `release/v0.8.7`.

## Production audit

The read-only inspection of [Songs: Ohia](https://muzeum.fm/releases/11) found 13 base slots, zero additional slots, and zero track listening preferences. The retained Release revision 250 includes a verified source slot from the [2004 vinyl](https://musicbrainz.org/release/37969e2b-b9bf-4fda-bf8b-5c58000ffdbb) for Greenbrier, source recording `37a4c6c0-a300-44d5-88fb-0dbc40c790f5`. The catalog had no matching canonical recording, admission receipt, legacy membership link, or matching observations. The retained source slot does not provide a duration.

The [membership safety correction](https://github.com/harvj/muzeum/commit/612c15c) separated the earlier combined checkbox action into explicit admission and a listener preference. Evidence-only appearances moved out of the membership table. [Listener-scoped configurations](https://github.com/harvj/muzeum/commit/7442b37) later hid the admitted-track checkbox when a configuration was selected and bypassed its preference in release totals.

## Candidate behavior

The release page shows each admitted additional recording once in a compact table. Its inclusion checkbox works across fallback and preferred configurations, and an overlapping track counts once through the configuration. The existing evidence-specific admission continues to use the same catalog slots and recording resolver. Source evidence remains inspectable separately.

Reclassification requires explicit confirmation and an already verified original canonical tracklist with the same canonical recording. It journals the retired provisional slots and destination revision in the catalog audit. It preserves the recording, listening decisions, source evidence, and observation assignments. The original-release fixture in the request test is disposable and makes no historical claim about Greenbrier.

- [Exact-SHA CI](https://github.com/harvj/muzeum/actions/runs/46168080978)
- [Disposable Linux activation and rollback](https://github.com/harvj/muzeum/actions/runs/46168108925)

## Browser acceptance

All 12 shared Chromium steps passed on the exact sealed disposable candidate with native Auth. The release-page case admitted Greenbrier from the retained source evidence, used the keyboard to opt in, verified the preference across desktop and mobile reloads, then saved an exclusion. The first run timed out at logout after completing the release-page scenario. The passing rerun verified the Auth revocation and private-route boundary as well.

- [Desktop](desktop-greenbrier-membership.png)
- [Mobile](mobile-greenbrier-membership.png)
- [Shared Chromium report](shared-chromium.json)
