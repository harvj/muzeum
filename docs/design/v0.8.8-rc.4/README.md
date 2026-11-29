# Tithe publication and recording identity review

The 2011 There Are Rules original retains its 12 numbered tracks and Tithe
at position 1. Production assessment 359 has separate 12-, 14-, and 18-track
source editions. The 2021 deluxe edition supplies evidence for six appended
recordings.

| Track | Verified publication and canonical treatment |
|---|---|
| Your Petty Pretty Things | 2010 Simple Science EP, track 1. The publisher documents the EP material on the deluxe, and the source durations agree within 367 ms. |
| Tommy Gentle | 2010 Simple Science EP, track 3. The publisher documents the reuse and the source durations agree within 813 ms. |
| How You’re Bound | 2010 Simple Science EP, track 4. The publisher documents the reuse and the source durations agree within 566 ms. |
| Past Is Past | The checked 2011 14-track There Are Rules edition, track 13. The aligned 2021 bonus differs in duration by 13 ms. |
| Walk ’Em With Grace | The checked 2011 14-track There Are Rules edition, track 14. The aligned 2021 bonus differs in duration by 489 ms. |
| Neverending | The checked 2021 digital deluxe edition reports January 21, 2021. The band's Bandcamp issue reports September 3, 2021. An exact MusicBrainz browse returned the digital issue as the only appearance and a bounded search returned no earlier recording candidate. |

The complete 2010 EP contains four tracks, including Keith Case at position
2. The latter has the same recording identifier in the verified EP and
original album. The three named EP bonus tracks have different MusicBrainz
identifiers on the deluxe. The named group of songs, aligned program,
credits, durations and publisher documentation support the reviewed
identity mapping. The two 2011 bonus tracks have aligned adjacent
positions and matching credits and near-identical durations across editions.
The mappings do not establish identical audio masters. Existing canonical
source conflicts require their own review and are never merged by admission.
Each admitted source mapping is recorded in the existing source decision
journal with its evidence URLs and duration comparison.

The proposal offers Simple Science once as a separate 2010 EP and Past Is
Past, Walk ’Em With Grace and Neverending as explicit additional-recording
choices under There Are Rules. No deluxe sibling is proposed. The rc.3
nullable parent reference and legacy read support remain for compatibility.
The new candidate adds no migration.

- [Band’s complete EP listing](https://thegetupkids.bandcamp.com/album/simple-science)
- [Checked 2010 EP](https://musicbrainz.org/release/bf749bce-3700-4169-ac1b-80404b2511e5)
- [Polyvinyl deluxe notes](https://www.polyvinylrecords.com/products/the-get-up-kids-there-are-rules-deluxe-edition)
- [Checked 2011 expanded edition](https://musicbrainz.org/release/2cb27d8e-6ca6-4cde-861e-53271f993bdb)
- [Checked 2021 digital deluxe](https://musicbrainz.org/release/96fdedfd-ba26-4ff4-a7bc-faf54879f158)
- [Bandcamp deluxe issue](https://thegetupkids.bandcamp.com/album/there-are-rules-deluxe-edition)
- [Protected PR](https://github.com/harvj/muzeum/pull/61)
- [Exact-SHA CI](https://github.com/harvj/muzeum/actions/runs/46218919917)
- [Disposable Linux deployment](https://github.com/harvj/muzeum/actions/runs/46218925306)

## Production activation

GitHub deployment 8139494977 succeeded at
`3b7b1d3213bad85c9452c08d0d8093074b8cf96f`. The production artifact SHA-256 is
`c457427cdd2271f98e57b6e1d18b6085e9b35fd0c51770ae0b5ba53d9054e9c2`.
Protected main contains the exact source. The footer shows v0.8.8-rc.4,
the health endpoint returned HTTP 200, and web, Solid Queue, Auth, private
route boundaries, and neighboring services passed verification. Production
catalog, observations and listener preferences matched the pre-deploy
fingerprints. Tithe still had nine unresolved observations and no sibling
release had been admitted. The sealed rc.3 rollback remained available.
No new migration was required.

Shared Chromium verified all fourteen steps on the exact candidate,
including the complete EP, three additional admissions and canonical rows in
both themes and viewport sizes. Earlier disposable runs completed the Tithe
checks and timed out at logout. The unchanged candidate passed the complete
workflow on a traced rerun.
