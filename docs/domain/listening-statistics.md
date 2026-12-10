# Listening statistics and rankings

Status: **Authoritative accounting semantics.** See [principles](principles.md) and [release assignment](release-assignment.md).

Apply identical listening accounting to every canonical Recording ID. Provider associations may improve discovery, but they do not grant additional credit or transfer one listener's decision or inclusion preference to another listener.

## Definitions

**STAT-001 — One observation, one listening event.** An accepted scrobble contributes at most one play to any disjoint accounting total. Duplicate provider deliveries do not create extra plays. Ambiguous identical same-second deliveries cannot be resolved with invented source event IDs; distinguish pending ambiguity from accepted plays.

**STAT-002 — Recording totals.** A recording's play count is the number of accepted, currently resolved plays of that recording in the listener's authorized archive. Recording listening time derives from those plays under a consistent documented duration policy. Release credit never changes these totals.

**STAT-003 — Release listening uses the listener’s effective configuration.** A preferred verified configuration counts the distinct effective observations of its admitted recordings, regardless of the source album string. Repeated positions count each recording’s observations once. Without a configuration preference, the admitted base counts. In either case, the listener may include explicitly admitted recordings outside that tracklist. An included recording counts once even if it later appears in the preferred configuration. Retaining source evidence alone never counts or admits a recording. Configuration selection changes release totals and history without changing recording totals or asserting the edition played. Keep all selection and inclusion revisions.

**STAT-004 — Union for combined contexts.** Use the union of distinct observations across selected releases for combined counts and estimated listening time.

**STAT-005 — Primary metrics.** Rank recordings by play count, with estimated listening time secondary on recording details. For artist and release contexts, report estimated listening time first and play count second. On the Artist page, use play-count bars for Recordings and listening-time bars for Releases.

**STAT-006 — Avoid double-counting within a collection.** A recording appearing more than once in a release's track list must not silently duplicate its full recording history in collection-level distinct-play statistics. Track-list presentation can show each position, but aggregation must specify whether counting distinct recordings/plays or track slots.

**STAT-007 — Artist totals are separately attributed.** Artist history derives from verified credits on effective canonical recordings, including featured artists. Count distinct observations once per artist regardless of repeated credits or overlapping release memberships.

**STAT-008 — Rebuildable derived data.** Counts, rankings and charts are projections of immutable observations and current scoped decisions. They must be reproducible and recalculated or incrementally corrected when assignments change. Source and decision history are authoritative; materialized totals are not.

**STAT-009 — Individual play exclusion.** The Muzeum archive owner can exclude a single source observation through a listener-scoped, auditable decision. Ignore it in ordinary Plays, Resolution, owner profile projections, and all derived listening statistics. Import deduplication continues to see the immutable observation. Preserve recording and release assignments and other listeners’ views. Retain the exclusion for future restoration.

**STAT-009 — Duration uncertainty must be visible.** Sum positive canonical recording durations across distinct effective observations to estimate listening time. Count observations without known durations in the play count and show the coverage of the estimate. A scrobble cannot establish actual elapsed playback.

**STAT-010 — User/account scope.** Shared Last.fm source accounts must not cause double counting for a user. Users with the same source archive may have different totals because their effective recording assignments differ.

**STAT-011 — Scrobble is not proof of complete playback.** Last.fm is authoritative for what it reported, not a guarantee of the duration or completeness of actual listening. A scrobble of a recording containing a guitar solo counts as a scrobble of that recording; it does not prove the listener reached the solo's timestamp. Keep recording-level exposure queries distinct from measured passage-level playback. Conversational wording such as "how many times have I heard" may be answered naturally, but label the underlying metric accurately. Do not manufacture playback completion, elapsed listening seconds or additional events.

**STAT-012 — Queryable listening preferences and annotation coverage.** Future "favorites" and "what next" queries may combine counts, recency and explicit listener preferences, with transparent criteria rather than assuming most-scrobbled equals favorite. When filtering by musical events, distinguish known matches, known nonmatches and unannotated/unknown recordings. Count distinct scrobbles of qualifying recordings without multiplying by the number of solos or contributors; passage-level exposure requires independent playback evidence.

## Worked example

The canonical Radiohead recording *Fake Plastic Trees* has **150 accepted plays** (illustrative). Both *The Bends* and the *Fake Plastic Trees* single contain that recording. Each release's track listing displays 150 plays for that recording. The recording page also displays 150.

The album and single each show 150 contributed observations. Their combined history contains 150 unique observations. Estimated listening time across both likewise uses those 150 observations once.

## Open questions

- Treatment of unresolved recording identity in aggregate totals.
- Whether releases with identical song collections but different ordering should be merged for ranking.
- Presentation of partial/incomplete listening sessions and confidence of release credit.

### Sibling releases

Each admitted sibling counts distinct observations for its own recording
memberships. Its parent retains a separate listening history. Sibling admission
excludes recordings already admitted within that release family. Reclassification
removes sibling membership and keeps every observation assigned to its recording.

## Revision history

- 2026-12-03: Specified identical accounting across providers and listener-specific attribution.

- v0.5.0: Defined overlapping membership, verified featured credits, listening-time estimates, and duration coverage.

- 2026-11-17: Clarified Last.fm's observation authority, non-guaranteed playback, and future shelf-selection/temporal annotation query semantics.

- 2026-11-17: Initial distinct membership-versus-credit and ranking semantics.

- 2026-11-23: Approved base-track defaults and revisable per-release track inclusion and exclusion.
- 2026-11-23: Made base tracks mandatory in release listening totals. Only additional tracks have listener-scoped controls.

## Default release rankings (revised for v0.8.5)

Rank eligible canonical releases by estimated listening time, breaking ties by title and canonical ID. A verified canonical release with qualifying resolved observations in the listener’s effective membership is eligible regardless of publication chronology. For a release with zero qualifying plays, retain the original-context or verified member first-publication default. Publication evidence and uncertainty remain separate from listening totals. A listener’s latest explicit inclusion or exclusion supersedes the default. Keep preference history without changing catalog membership or observations. Release detail, catalog totals, artist release rankings, and combined histories use the applicable included memberships for the listener. Release-ranking eligibility stays independent of the track-level calculation. Count distinct effective observations within each result, and use the union of observations for combined totals.

**STAT-013 — Confirmed short-track inferences are separate.** Record confirmation
or rejection in the listener’s inference decision history. An inference does
not add a Last.fm observation, modify recording or release attribution, or
contribute to existing counts, minutes, rankings, histories, or combined totals.
Confirmed inferences are visible as such in private review. Any future combined
observed-and-inferred metric requires an explicit accounting decision about
deduplication against later observations, superseded evidence and overlapping
releases, plus separately labeled observed and inferred contributions.

## Song listening history

Existing Plays, recording rankings and histories remain recording-based. Related recordings keep their independent totals. Release membership and artist statistics retain their established attribution and eligibility rules. Song aggregation belongs to dedicated Song views and explicitly Song-oriented queries. v0.9.4 introduces no Songs navigation or global statistics switch.

Count distinct eligible plays across the current explicit Song attribution and effective recordings associated with the Song. A song-only attribution contributes to Recording unspecified. It contributes no recording duration or recording/release membership count. A change of recording inside the Song transfers recording credit while keeping one Song play. Apply exclusions and archive access rules before aggregation.

## Reconciled recording sets

After selecting the effective Play decision, project its retained Recording target onto the current survivor. Count that Play once per applicable Recording and Song result. Apply each listener’s release configuration and additional-recording preferences to the existing source memberships before projecting and taking the union. Both releases can count the same eligible Play individually. Combined counts and estimated duration use the distinct Play union. The survivor’s canonical duration is the default, and an explicit choice can select another supported duration from the set. Retain source and track durations. Reversal restores the preceding identity and duration projection while every Play decision retains its selected Recording.

**STAT-014 — Native Plays.** Native and imported Plays use the same recording-first statistics. Native capture retains the reported local minute and time zone, and marks inferred subsequent starts as estimated. Unknown durations contribute plays without inventing elapsed time. An unknown duration stops the timestamp estimate, with the last known anchor retained for ordering. Estimated starts may cross midnight. Corrections and reversals retain immutable prior observations and change their inclusion in the listener's effective history. Submission keys prevent retry duplication without imposing any equality rule on distinct listening events across sources.

**STAT-015 — Effective musical colors decorate listening statistics.** Use the listener's effective ordered palette, up to two colors, in charts and catalog listening displays. Personal colors, deliberate shared choices and eligible automatic Artist colors follow the ordinary precedence and inheritance rules. A secondary color does not divide listening time or create additional plays.

**STAT-016 — Personal resolution dashboard.** Count unique exact imported scrobble surfaces in the listener's authorized archive after exclusions. A surface is resolved when one of its included observations has an effective Recording or Song attribution. Canonical knowledge counts use distinct effective identities and listener-specific release participation. Musical character counts each represented Recording once, dividing a two-color palette evenly and keeping neutral Recordings in the denominator. See [dashboard definitions](../v0.11.3/personal-resolution-dashboard.md).
