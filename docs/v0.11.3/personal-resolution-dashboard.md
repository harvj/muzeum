# Personal Resolution Dashboard

The authenticated Resolution index starts with the listener's coverage and effective library, followed by suggested resolutions. **View all surfaces** opens the full inventory. Existing filtered URLs and investigation, decision, and history routes retain their behavior.

## Personal metrics

- **Coverage** reuses the v0.11.2 definition of an exact source-account, reported Artist, Album and Track tuple. It includes imported observations in the listener's active archives and respects play exclusions. A tuple is resolved when at least one of its eligible observations has an effective Recording or Song attribution under the ledger, including inherited and individual decisions. Native Plays do not enter this scrobble-surface denominator. Recommendations require a wholly unresolved surface. The explicit Unresolved inventory filter still includes unresolved observations on partly resolved surfaces.
- **Canonical knowledge** includes resolved imported and native listening. Count effective canonical Recordings after consolidation and count the distinct credited Artists of those Recordings. Count explicit Songs and current linked Songs for Recordings without an explicit Song on their observation. Count each Release once when its effective listener configuration or included membership contains a heard Recording. Song-only attribution supplies a Song without assigning a Recording, Artist credit or Release membership. These are participation counts, with no claim about an edition played or release-ranking credit.
- **Musical character** uses each distinct effective Recording once. One color receives the whole share, two colors receive half each, and an unassigned Recording goes in the neutral segment. Percentages use all represented Recordings as the denominator. Personal, shared and inherited decisions follow the ordinary palette precedence. The five largest non-neutral shares appear in order, with ties in Guide order. If fewer colors are represented, only those shares appear.

## Recommendations

Rule `resolution-priority-1` considers the union of the 120 highest-volume and 40 most recent wholly unresolved surfaces. It suggests up to 12. Each suggestion is one keyboard-accessible link into the existing observation review. Its reason remains visible in the row. Recommendations themselves issue no provider requests.

The score assigns four points per bit of unresolved play count up to 36, eight points for activity in the past 30 days, up to 16 points for resolved related surfaces and up to eight for unresolved related surfaces. Related surfaces share exact nonblank Artist and Album strings in the same archive. A matched canonical Release title adds 10 points, or other matched canonical names add four. Those matches include retained alternate and multilingual names of Artists, Songs, Recordings and Releases. Reviewable retained evidence adds 12 points. Matching newer catalog evidence or a later related resolution adds six. Missing Album context costs five points when there is no retained candidate. Break ties by unresolved play count and then observation ID.

Matching names are discovery clues. They authorize no assignment. In-progress investigations stay out of the suggestions. Exhausted investigations without a reviewable candidate stay out until related decisions or matching catalog evidence changes. The full inventory remains available for explicit review.

## Refresh and privacy

Ordinary dashboard requests read a bounded private cache entry keyed by the listener and exact active grant and archive pairs. Revoked grants make old results inaccessible immediately. Personal decisions and play exclusions mark the snapshot stale while the last valid snapshot remains available. A dedicated worker refreshes the snapshot asynchronously in a bounded read transaction. It shares the effective imported attribution work between coverage and canonical counts. Closely spaced changes are coalesced, and active dashboards request a refresh after five minutes for catalog, configuration, and incoming listening changes.

A confirmed decision suppresses the matching recommendation from a retained snapshot while the worker refreshes coverage, canonical counts, and the recommendation pool. Context carried from the dashboard or surface inventory is signed for the listener and restores the corresponding page after successful resolution. Plays retains its existing signed return path.

There is no public endpoint for personal snapshots. Dashboard responses are private and non-cacheable by intermediaries. Background work computes metrics and priorities only. Opening an explicit review link continues through the existing resolution workflow.
