# Publication intelligence and MusicBrainz contribution

## Contribution contract

Muzeum prepares a draft scoped to the authenticated listener and originating play. Draft revisions create new rows. The release editor receives a browser POST under the listener's MusicBrainz session. Only the contribution page permits this additional form destination. The callback carries the draft ID and signed Plays context. A return value is an untrusted release identifier. The listener explicitly requests an ordinary verification job, which retains the draft reference. The existing release editor and normal Muzeum confirmation remain the editorial and catalog write boundaries, respectively.

MusicBrainz documents release-group reuse, artist credits, ordered media and tracks, existing recording bindings, edit notes, source relationships, and a redirect URI with a returned release MBID. Pending or abandoned edits can remain drafts. A listener can paste a release link and retry. Failed searches and HTTP 503 responses mean investigation coverage is incomplete.

[MusicBrainz Release Editor Seeding](https://musicbrainz.org/doc/Development/Seeding/Release_Editor)

## Provider options

| Source | Access and limits | Decision |
| --- | --- | --- |
| Spotify | Official oEmbed accepts a known album URL and provides presentation metadata. Web API development mode requires an eligible Premium account and registered app. Developer terms restrict transfer of Spotify content. | Link to a listener-inspected release and accept listener-supplied factual evidence. Keep a future acquisition adapter contingent on permitted use and credential review. |
| Apple | Apple's public iTunes Search API supports album discovery without a personal account or developer token. Apple Music Catalog uses a developer token. The public API has limited capacity. | Offer an explicit, bounded US storefront lookup and link to plausible exact artist/album matches. Storefront results are leads and do not establish original dates. |
| Bandcamp | The published OAuth API covers account, sales, and merchant operations. | Accept attributable artist and label source links. A general catalog-search contract remains open. |
| SoundCloud | Official public search uses a registered application and access token. Current registration documentation requires Artist Pro and enforces per-application quotas. | Defer pending a demonstrated case and expense authorization. Distinguish uploads from official publications. |
| Discogs | Database API terms restrict some uses. Muzeum's previous live Discogs adapter is retired. | Evaluate access terms before any new activation. Retain current historical evidence. |
| Artist and label sites | Public pages and supported feeds vary by publisher. | Accept attributable links and review the publication date, edition, and ordered program. Add publisher-specific adapters where there is a usable access contract. |

Provider documentation: [Spotify oEmbed](https://developer.spotify.com/documentation/embeds/reference/oembed), [Spotify developer policy](https://developer.spotify.com/policy), [Apple Search API](https://performance-partners.apple.com/search-api), [Bandcamp API](https://bandcamp.com/developer), [SoundCloud API](https://developers.soundcloud.com/docs/api/), [Discogs API terms](https://support.discogs.com/hc/en-us/articles/360009334593-API-Terms-of-Use).

## Canonical identity

Existing recordings and releases already have stable local database IDs, but important admission paths require verified MusicBrainz identifiers. Edition validation requires an edition MBID and individual recording and track MBIDs. Provider recording bindings and reconciliation preserve prior identities separately from effective projection.

Keep this contract for the first contribution release. A future provider-independent design should admit against a local evidence-backed edition and slot record, attach provider namespaces as additional external identities, and reuse append-only reconciliation for subsequent identity correction. That change requires a review of slot uniqueness, release grouping, reversibility, and playback projections. Contribution preparation provides no reason to migrate those identities now.

## Publication chronology and core programs

An edition date and a release-group launch date can differ in precision. Intersect their supported intervals while retaining each assertion. Complete exact membership is still required. A later appearance stays a later appearance while original research is open.

The reviewed standard-program mechanism identifies a checked core track sequence. A checked regional program retains its own publication date and track evidence. Additional recordings are offered through the existing explicit review mechanism and retain existing listener inclusion semantics.

## Acceptance cases

- **Fontaines D.C.** The observed source uses a track-like album caption. An incomplete MusicBrainz search is inconclusive. The public artist entry identifies Fontaines D.C. as `fd87acc7-e0a0-4a45-bc2a-d2ab5c10be68`. The Spotify release link identifies the session as a single. Confirm the two live track slots and durations against the source before seeding. The rights line belongs in the evidence note unless a label relationship can be separately verified.
- **Bloc Party.** The MusicBrainz release group lists a January 24 Japanese edition with 13 tracks and a February standard program with 11. The track sequence through SRXT defines the reviewed core. The regional bonus tracks remain available for explicit admission.
- **The Promise Ring.** The edition assertion `1997-10` is compatible with a more precise group date in that month. Exact string equality discarded the already checked original program and left a compilation proposal when the remaining edition lookup failed.
- **McCoy Tyner.** A later edition verifies the 8:28 studio identity. A 1976 vinyl reference remained unchecked after a provider failure. The checked reissue and compilations can be shown as appearances, with the vinyl still a verification target.

[Fontaines D.C. artist identity](https://musicbrainz.org/artist/fd87acc7-e0a0-4a45-bc2a-d2ab5c10be68) · [Spotify session](https://open.spotify.com/album/5Ln7qNfcRg8pXZnb3p76Fd) · [Bloc Party release group](https://musicbrainz.org/release-group/d6c00b51-9bb6-3d44-8313-0424fc7b0c9a) · [McCoy Tyner release group](https://musicbrainz.org/release-group/a0295d3e-0075-3e91-9d66-92fce50d2a74)
