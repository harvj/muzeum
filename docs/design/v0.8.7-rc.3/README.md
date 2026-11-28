# Muzeum v0.8.7-rc.3 owner review

Source `739846f8217f16000c85d58ed87fdd7c5a819966`.

## Heartland and Live Instinct

The [1980 Jeopardy tracklist](https://musicbrainz.org/release/c619e486-4dca-4d5e-b6b8-e802a57eec40) has eleven tracks. Its track two is studio recording `a79f2c69-4372-4ac3-a357-8b52764a3373`.

The [2001 Jeopardy release annotation](https://musicbrainz.org/release/d0f2193d-45cd-476d-8493-ee10684e55de) attributes slots 12–15 to [Live Instinct](https://musicbrainz.org/release/6d5bf7ed-5bb8-46b6-854e-f25dc95051c5). The 1981 Dutch vinyl and the later reissue have the same four live titles in order. Their exact MusicBrainz recording identities differ.

| Title | 1981 vinyl recording | 2001 reissue recording |
| --- | --- | --- |
| Heartland | `84cc71b4-b552-4755-8ecd-4f7a381dcd69` | `516cdf62-e8af-4d44-9aa2-e6dc7575d546` |
| Brute Force | `43222b8d-4eda-4b55-ac91-f3786f4a669e` | `41fcf1fe-1b56-47a6-bd59-ae4ee7baab5f` |
| Jeopardy | `f634b6c9-1741-43ac-9138-09021dd40732` | `c6a09ffc-b408-409b-a64e-e3c2dfdcff55` |
| Coldbeat | `e43ee9d4-9c43-4866-8b8c-de97e975874d` | `3961f34d-c011-426d-9eb0-001fab9a3894` |

The annotation supports the release-program relationship. Exact recording identity across the two editions remains unverified. The four reissue recordings also appear in the [2014 expanded collection](https://musicbrainz.org/release/1ca2938b-a5a5-4d7a-baba-ea29acde0eca). The other two additional entries, “Night Versus Day” (`c1aef945…`) and “Desire” (`a64379c7…`), are same-title album appearances with different IDs from the checked original slots and no verified equivalence. Neither belongs to the four-track vinyl program. MusicBrainz files the vinyl as a Single, while the reissue annotation calls the program an EP.

Muzeum groups exact, independently checked original appearances and links to optional admission. The EP fixture exercises both eligible exact membership and the real ID mismatch. Production admission is pending further identity evidence.

## Investigation receipts

Heartland refresh `233` completed with one external request, HTTP 503 on the *Jeopardy* release-group browse, and a retained pending group. The old worker marked the receipt imported. Refresh `234` completed with seven external requests and seven finished Solid Queue executions for the same catalog import, zero failures, and zero retry attempts charged. The logs show sequential runs at the global request-spacing boundary. Verified editions were available in the resulting assessment.

Normal short provider spacing now stays inside the active lease, outside database locks. Longer waits retain the existing queue schedule with a reason. A pending publication lookup is recorded and displayed as incomplete. The existing caps and lease checks still apply.

- [Protected PR](https://github.com/harvj/muzeum/pull/52)
- [Exact-SHA CI](https://github.com/harvj/muzeum/actions/runs/46162703619)
- [Disposable Linux deployment and recovery](https://github.com/harvj/muzeum/actions/runs/46162728524)

## Shared Chromium

The exact candidate passed all eleven disposable native-Auth steps on retry. The first run completed both recording workflows and produced the four theme screenshots before timing out at logout verification. The passing run verified logout and both private Archive boundaries.

- Heartland heading [desktop light](desktop-heartland-heading-light.png), [desktop dark](desktop-heartland-heading-dark.png), [mobile light](mobile-heartland-heading-light.png), [mobile dark](mobile-heartland-heading-dark.png)
- [Heartland confirmation preview](desktop-release-backed-heartland.png) and [Crash confirmation preview](desktop-release-backed-crash.png)
- [Shared Chromium report](shared-chromium.json)

## Production review

The [guarded deployment](https://github.com/harvj/muzeum/deployments) completed as deployment `8132144967` from exact source `739846f8217f16000c85d58ed87fdd7c5a819966`. The public footer displays v0.8.7-rc.3. Web, Solid Queue, Auth discovery, and anonymous private-route denial passed. Neighbor process identities and catalog, preference, observation, and decision fingerprints matched before and after activation. No migrations were pending. Read-only counts confirmed 19 assigned Crash observations, four unassigned Heartland observations, and zero canonical Live Instinct releases. The rc.2 rollback seal verified.

- [Production artifact identity](production-artifact.json)
- [Live Heartland review](https://muzeum.fm/resolution/293210)
- [Protected merge](https://github.com/harvj/muzeum/pull/52)
