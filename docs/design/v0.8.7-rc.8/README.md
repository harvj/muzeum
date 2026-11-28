# Muzeum v0.8.7-rc.8

Candidate `d66c3730991436c560a52d4f65865b236d54a691`.

The HOT TO GO! review shows one complete 14-track album configuration, with HOT TO GO! at 7 and Pink Pony Club at 11. All 17 checked MusicBrainz releases remain inspectable. The two clean sources retain separate recording MBIDs for positions 1, 2, 5, and 12. Their recording links appear in source evidence. Grouping the musical program neither normalizes those IDs nor adds recording identity decisions. A disposable admission verified 14 canonical track memberships, 14 recordings, and zero source alias decisions.

Muzeum requires corroboration from aligned track titles, artist credits, durations, and shared exact recordings before grouping censorship differences. Separate takes, mixes, live recordings, and materially different orders stay distinct. Existing admitted content-rating variants keep their historical source IDs. Saved preferences remain attached to their snapshots and continue to drive the same listening totals.

- [Protected PR](https://github.com/harvj/muzeum/pull/57)
- [Exact-SHA CI](https://github.com/harvj/muzeum/actions/runs/46196969242)
- [Disposable Linux deployment and recovery](https://github.com/harvj/muzeum/actions/runs/46196973064)
- Tracklist [desktop](desktop-midwest-princess-tracklist.png) and [mobile](mobile-midwest-princess-tracklist.png)
- Source IDs [desktop](desktop-midwest-princess-source-ids.png) and [mobile](mobile-midwest-princess-source-ids.png)
- [Shared Chromium results](shared-chromium.json)

All 428 local Rails and Chromium examples passed. Shared Chromium passed all 13 checks against the exact sealed disposable candidate. Two preceding browser runs reached the final logout step successfully, then failed the private-boundary assertion when an older concurrent Shell navigation overwrote the logout session cookie. The same-artifact run passed with the existing harness and assertions.
