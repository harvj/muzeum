# v0.10.2 Provider-independent canonical identity

## Existing boundaries

| Area | Existing dependency and intended change |
| --- | --- |
| Catalog keys | Artist and Recording database MBID columns already permit null values. Their Rails presence validations still block local creation. Release and Song already have independent internal IDs. Keep all canonical primary keys and legacy MBID indexes. |
| External associations | Existing MusicBrainz fields and recording source decisions resolve provider IDs. Add a typed, globally unique association by provider, kind and external ID. Read the association and legacy mappings together during transition. Disagreement requires explicit review. |
| Admission and credits | Store and canonical edition validation take MusicBrainz-shaped inputs. Add a normalized checked publication contract and reuse existing artist, recording, Song, release and credit rows. Preserve contributor order, credited names and join phrases in source evidence. |
| Edition and slot evidence | Base track slots require a provider track MBID today. Edition snapshots require an edition MBID, and batch review relies on it. Introduce an internal verified edition reference with source-specific optional IDs. Bind the ordered program to an immutable evidence snapshot. Never fill legacy MBID fields with synthetic keys. |
| Recording decisions and reconciliation | The listening ledger, reconciliation projection, version descriptions and Song links use internal IDs. Preserve historical MusicBrainz source decisions. Resolve verified aliases to their canonical recording before applying the existing reconciliation projection. |
| Local discovery and grouping | Workspace candidates and grouping assume MusicBrainz identifiers in several paths. Add typed internal candidate selection and retain a MusicBrainz adapter for existing search and publication qualification. Treat release-group IDs as grouping evidence and distinguish editions from publication identity. |
| Statistics and refresh | Memberships and listening totals use recording and release IDs. Preserve those projections. Jobs that need MusicBrainz should require a verified association and skip entities without one. External evidence refresh is a separate adapter operation. |

## Evidence and admission

Resolve provider identifiers to existing global entities first. Corroborate the credited artist using the specific provider artist identity or an attributable cross-provider relationship. An uncorroborated name match may open a review. It does not authorize reuse, a new same-name artist or a merge. Keep the external ID namespace case-sensitive where the provider does.

Validate a complete ordered program, retain original assertions and date precision, and use a specific verified track to identify the observed recording. The ordinary Preview should authorize the catalog operations and the scoped personal decision in one transaction with existing expected-head checks. Unsupported metadata stays unknown. Subsequent MusicBrainz association should link to the same identity without copying history or re-admitting the release.

The first code slice adds an association table and a resolver that also reads legacy MusicBrainz claims. The existing canonical import Store consults it before creating an Artist or Recording. It has no public admission route. The write API expects evidence already verified by its caller. URL syntax validation is only an input check. Source verification and listener authorization belong to the admission layer.

## Acceptance evidence and provider access

Spotify's public artist page identifies a particular wonder profile and lists Beat It at 2:12. The Talk2Me embed links separate artist profiles for wonder and 905aido, including the same wonder profile. The public track link corroborates title and artist, and a secondary listing corroborates September 17, 2025. The exact single edition and complete program still require primary publication evidence. MusicBrainz returned 404 for the exact Spotify artist URL relationship, no results for the 905aido artist query, and HTTP 503 on both recording searches. The broad wonder search returned many name matches. These results leave catalog coverage incomplete. Search artist, recording and release identities independently, check an exact external URL relationship where possible, and record coverage and provider failures.

- [Spotify wonder artist evidence](https://open.spotify.com/embed/artist/4egc04cPnCS54Cp5Hz3IuE)
- [Spotify Beat It track](https://open.spotify.com/track/3tE37tOTsIrzCqwHhZapfx) · [Secondary date evidence](https://www.mystreamcount.com/track/3tE37tOTsIrzCqwHhZapfx)
- [Spotify Talk2Me credits](https://open.spotify.com/embed/track/5B5ey1cVt8zhFojbE59YGS)
- [MusicBrainz lookup, search and rate limits](https://musicbrainz.org/doc/MusicBrainz_API)
- [Spotify developer access and quota](https://developer.spotify.com/documentation/web-api/concepts/quota-modes) · [Spotify Developer Policy](https://developer.spotify.com/policy)

Separate available metadata from permission to retain and reuse it in the shared Muzeum catalog. Prefer attributable publisher metadata and permitted structured sources. Accept a source URL with structured listener-supplied assertions and explicit review when retrieval is unavailable. No runtime AI or new recurring expense is needed for that path. Spotify oEmbed provides a title and embedding data. Its response contract does not supply publication dates, ordered programs or stable artist credits. General automated Spotify acquisition remains open pending an access and storage policy decision.

## Rollout and recovery

First qualify the additive identity schema with no admission or association writes in production. A populated rollback reader must support internal candidates, nullable legacy identifiers, prior and provider-neutral edition evidence, provider association conflicts, and existing reconciliation decisions. Before enabling writes, rehearse encrypted backup and isolated restore of all four databases with non-MusicBrainz rows present. Verify that rollback preserves those identities, resolutions, and statistics. A disposable replay confirmed that v0.10.1 can still read the preexisting recording after the additive schema change, but does not recognize a later association held only in the new table. Stable v0.10.1 alone cannot qualify as the rollback reader. Keep production activation gated on a reviewed migration hash, exact CI, signed Shell qualification and a populated recovery rehearsal.

The acceptance matrix must include two listeners sharing the same global artist and recording while retaining distinct decisions, artist homonyms, ordered collaborations, retry and conflict cases, multiple external IDs, later MusicBrainz association without ID changes, and identical accounting for both admission paths. Run the contribution lifecycle and sustained archive checks before activation.

## Admission policy clarification

Global duplicate investigation starts with Muzeum and its accumulated associations. Admission depends on affirmative evidence for a distinct musical identity and exact membership in a checked, complete publication. Provider outage, search coverage, and an association that has yet to be discovered do not change this standard. Retain the originating investigation and its remaining research separately. Positive verified cross-provider links can enrich an existing entity automatically. Conflicting canonical targets remain explicitly reviewed.

The initial structured Resolution path accepts listener-checked HTTPS sources, the ordered credits, date precision, and a track count that must match the supplied program. It supports one shared credit across the program. The feature is gated off in production. Preview binds the existing entity targets and listener scope, then rechecks them before the transaction writes any catalog rows or personal decisions. Additional recordings in the same program keep normal membership semantics. MusicBrainz contribution remains independent.

Open qualification work includes the full signed browser, CI, compatible four-database recovery and archive-scale comparison gates.

## URL-first preparation

Resolution and MusicBrainz contribution use the same publication URL dispatcher. Spotify and SoundCloud provide embed captions through documented endpoints. Caption evidence cannot establish track order, duration, credits or release date. SoundCloud captions remain verbatim because uploader identity and recording credit can differ. Existing reviewed publication data can also prefill the date, type and track program. The admission form requests remaining facts from the listener.

A verified standalone recording uses the actual publication URL and the standalone publication type. Its single track membership records what was published without asserting a conventional single or album.

Bandcamp, Apple Music and other publisher URLs use the same review form with listener-checked metadata. Bandcamp's documented API concerns partner account, sales and merchandise operations. The existing Apple storefront search can locate candidates, but URL-first ordered program retrieval is still open. No new credentials or subscriptions are configured.

- [Spotify oEmbed](https://developer.spotify.com/documentation/embeds/reference/oembed)
- [SoundCloud oEmbed](https://developers.soundcloud.com/docs/oembed)
- [SoundCloud API access](https://developers.soundcloud.com/docs/api/)
- [Bandcamp API](https://bandcamp.com/developer)

### Structured catalog access

The Apple adapter uses the documented iTunes Lookup endpoint with the storefront and collection ID from the supplied URL. It fills the title, reported date, and track count. It fills the ordered program only when every single-disc position is present exactly once. It records millisecond duration precision and uses numeric storefront-independent identifiers for matching. Apple reports an artist caption and ID, so the adapter fills credits only when track and publication credit agree. Publication classification, multi-disc layout, and independently identified collaborator credits still need review. Storefront dates are source assertions. Album artwork, previews, and other promotional media are outside this integration.

Spotify's authenticated album and album-tracks endpoints describe release title and type, date precision, artist and track IDs, ordered tracks, per-track artists, and durations. Access requires a registered application and a valid access token. Development-mode and extended-quota access differ, and Spotify's terms govern retained metadata and transfers to another service. No such credentials or permission for this use were established here. Spotify's public embed endpoint cannot substitute for these catalog endpoints.

SoundCloud's supported authenticated API resolves public permalinks and exposes tracks and playlists. Its app registration documentation requires Artist Pro. A playlist title or an uploader profile does not establish publication type or credited artist identity. Full API use was left unconfigured. Bandcamp documents partner account, sales and merchandise APIs, with OAuth and approved access. No documented public Bandcamp catalog endpoint was established. Publisher-provided facts can still be reviewed through the shared URL flow.

- [Apple Lookup examples](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/LookupExamples.html)
- [Apple result fields](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/UnderstandingSearchResults.html)
- [Spotify album API](https://developer.spotify.com/documentation/web-api/reference/get-an-album)
- [Spotify quota modes](https://developer.spotify.com/documentation/web-api/concepts/quota-modes)
- [Spotify developer policy](https://developer.spotify.com/policy)

### Spotify leads and routine investigation

When the Spotify album caption agrees with the reported surface, preparation runs one bounded Apple storefront search and looks up its sole matching release. It checks the returned title, artist, complete track program and unique presence of the intended track. Ambiguous results leave the review fields available. Apple assertions retain their storefront and retrieval date. The supplied Spotify URL remains a discovery lead rather than a claim that both provider identifiers correspond to the same edition or recording.

Ordinary investigation can bind a newly discovered MusicBrainz Artist or Recording ID when its verified provider response links to an already established exact Spotify identity. Recording checks reuse existing verification requests. Artist verification makes at most one targeted lookup when the surface names one locally established Spotify artist and the investigation yields one possible new lead artist ID. A name match alone never writes an association. Contradictory targets are retained for review and block confirmation of the affected investigation candidate. No catalog entity, listening decision or membership is created by enrichment.

### Production migration boundary

The production guard compares the definitions of all existing columns. A simulated preflight reproduced its rejection of making `catalog_track_slots.track_mbid` nullable, which is required to represent an independent track slot without inventing a MusicBrainz identity. The migration leaves every existing row intact. The owner authorized preparing the hash-bound guard adjustment. Installation remains subject to separate Infrastructure review. The review should preserve all existing data fingerprints, index and trigger checks, and reject any other column-definition change.

The disposable recovery run encrypted and restored all four PostgreSQL databases, including a populated primary with a provider-independent Artist, Song, Recording and Release, a verified track slot, a listening decision, and a subsequent MusicBrainz association. The restored reader retained the same identifiers and attribution when admission was disabled. Production still requires a sealed compatible reader and the established recovery verification.
