# Recording resolution policy

Status: **Authoritative principles; candidate algorithms and thresholds are not yet approved.** See [principles](principles.md) and [release assignment](release-assignment.md).

A Resolution Preview may use sufficiently verified publication evidence from a supported source. Retain incomplete MusicBrainz coverage and outstanding research targets. Missing associations are normal. Admission neither requires proof of external catalog absence nor waits for an unavailable provider when sufficient independent evidence exists. Consult durable local identity associations before proposing new entities. A recording must have verified membership in a qualifying publication with a complete ordered tracklist. The listener explicitly confirms admission and the exact observation scope. A MusicBrainz contribution remains an optional editorial action.

Start independent publication preparation with one publication URL. Acquisition can differ by source, while the evidence review and admission decision are shared. Use structured metadata where supported and let the listener fill gaps from an attributable publication. Preserve the source's publication form, including standalone recordings.

A listener may supply a MusicBrainz Recording identifier when ordinary discovery misses a recorded version. Verify that exact recording and its qualifying publication evidence, show the original observed strings and canonical choices, and require explicit confirmation. Preserve the earlier assessment and the evidence supporting alternate credits or captions in resolution history. Verified aliases and explicitly reviewed publication captions may guide later searches for the same listener and archive. A learned caption does not establish equivalence or authorize attribution on its own.

An Artist, Song, Recording, or Release can have multiple established names. Retain language, naming category, and attributable source separately from the identity and original source captions. Entity detail headings may use an established English name, with the original in a smaller subtitle when the two differ. Compact views show the preferred name, falling back to the original when no preference is established. All established names remain searchable. Listener preferences apply to presentation. Provider aliases and reviewed publication titles may assist discovery. Observed strings and machine translations require verification before display as established names.


## Core contract

**REC-001 — Resolve observations to canonical recordings.** Last.fm artist/title/album text is evidence, not canonical identity. Multiple distinct observed strings may resolve to one recording. All compatible plays contribute to that recording's listening history and count. Distinct performances (studio/live, alternate take, remix) must not be merged merely because titles match.

**REC-002 — Keep recording identity and release membership independent.** A recording can appear on multiple canonical releases. Revising a verified catalog membership changes derived release histories while preserving the effective recording and original observation.

**REC-003 — Suggest candidates automatically.** Muzeum should find and rank plausible MusicBrainz recording candidates for observed artist/title combinations, with retained historical Discogs provenance and MusicBrainz as the active external provider. Provide a clear path to review alternatives and correct any play or compatible group. A high textual similarity is not proof of identity.

**REC-004 — Evidence is multidimensional.** Retain all Last.fm MBIDs verbatim as source claims. Discover and evaluate current candidates independently of those identifiers. Given the same observed strings and catalog evidence, changing a source identifier cannot change the candidate set, checked appearance, selected release context, ranking, or catalog admission. A reported edition identifier does not verify the edition played. Evaluate canonical artist/artist credit, normalized and original title, duration when reliably known, release/track context, version markers, neighboring listening context, and provider disagreements. Preserve contradictory evidence. A Discogs track listing alone cannot establish a specific MusicBrainz recording identity.

**Search interpretation contract.** A versioned, deterministic title interpreter may identify delimited mastering and performance descriptors as search evidence. It retains the exact source title, a proposed base title, recognized descriptors and their original text, unclassified title segments, and plausible competing readings. It returns no interpretation when the text supplies no explicit musical descriptor. An ambiguous shorter reading can help find candidates but does not count as a positive title match. A mastering year guides edition discovery and does not establish a separate performance or the edition played. Candidate ranking compares recording version evidence separately. Neither interpretation nor matching base titles establish equivalence or authorize an assignment.

**REC-005 — Scoping prevents collateral changes.** A reusable assignment can cover many *compatible* observations, but not every row sharing a normalized title. Distinguish source MBID claims, exact/normalized artist and title, album context, version differences, and user-specific exceptions. Applying a surface assignment updates effective interpretations, never immutable source payloads. User-scoped decisions must not change other listeners' interpretations.

**REC-006 — Record assessments separately from decisions.** Persist provider identifiers, candidate sets or sufficient reproducible evidence, assessment version, reason, uncertainty, actor, time, and the scope affected. Reassessment may conclude 'no change.' Accepted and revised assignments form an append-only, attributable history; the effective mapping can be indexed for efficient reads.

**REC-007 — Automation starts conservatively.** Candidate suggestions can be broad. Automatic acceptance requires demonstrated precision and guardrails against contradictory evidence; no unvalidated numeric score or threshold is policy. Preserve unresolved/ambiguous states rather than manufacture a canonical match.

**REC-008 — Resolution is asynchronous.** Do not block Last.fm ingestion on catalog providers. Trigger bounded downstream investigation from new observations, changed metadata, corrections or provider evidence. Prevent provider outages from interrupting source capture.

## Last.fm surface identity and listener precedence

**REC-010 — Exact observed surface.** A Last.fm recording surface is the tuple of observed **artist string, album string, and track string**, including a missing album as a distinct value. Preserve the source text; do not make lossy normalization, source MBID claims, or a provider's release choice part of the authoritative equality rule. Matching and investigation groups may incorporate additional evidence, but must not silently redefine exact-surface identity. Explicitly version any future change to equality semantics.

**REC-011 — Persistent user surface assignment.** When a listener explicitly assigns an exact surface to a canonical recording, that decision applies to **all existing and future scrobbles** with that surface in the listener's authorized archive, unless a particular scrobble has its own explicit exception. Do not copy the decision to each event as an immutable fact; resolve inheritance through the effective query. A later listener-directed surface revision changes inherited interpretations, not source observations or protected per-play overrides.

**REC-012 — Individual scrobble exception.** The listener may explicitly assign a particular immutable scrobble to a different canonical recording even when its observed artist/album/track tuple matches other plays. This decision affects that event only. It survives regrouping, provider changes, algorithm revisions, historical reprocessing, later arrivals, and revisions to surface defaults. Only the listener can revise it or explicitly return it to surface inheritance. No automated process may overwrite a manual per-scrobble assignment.

**REC-013 — Precedence for effective recording.** For the authorized listener and observation, use (1) current explicit per-scrobble decision, including explicit unresolved; (2) current explicit user+surface decision; (3) current accepted automatic surface resolution under the user's scope/policy; (4) unresolved. A listener's explicit return-to-inheritance decision removes that layer's *effective precedence*, not its historical ledger entries. If the listener's surface assignment is explicitly unresolved, it masks an automatic default. A user can revise or release their own manual choices; automation cannot.

**REC-014 — Cross-user learning without cross-user authority.** Another listener's surface resolution may inform candidate ordering or confidence as separately labeled evidence. It is never itself a binding recording decision for the current listener. Do not expose another listener's private history, scrobble details, identity, or correction rationale through such evidence. A shared archive may have one reusable automatic assessment while distinct listeners retain independent surface defaults and event exceptions.

**REC-015 — Assessment is not authority.** New MusicBrainz, neighboring-listen, or cross-user evidence may generate a fresh assessment or suggestion, even contradicting an existing manual assignment. Record that disagreement without changing the protected effective choice. Changed evidence with unchanged choice need not create a new decision. Record actual changes and user confirmations/rejections as attributable, append-only events.

**REC-019 — Explicit equivalence for checked album appearances.** When complete qualified editions in the same release group place plausible matching recordings at the same continuous track position, an authorized listener may explicitly associate an otherwise unassigned source identity with that position’s recording on a designated verified original reference. Matching slot captions and credits must support the comparison, and evidence of a different version or performance excludes it from this path. Retain both identity records, edition references, the track position, and the assessment in the source decision. The decision applies only to the reviewed recording. It establishes neither whole-edition equivalence nor identical audio. Reject conflicting existing canonical mappings and commit the source decision, verified membership, and listening assignment together.

**REC-020 — Publication-aware recording review.** A checked source track can prompt comparison with a verified canonical recording from a separately issued single, EP, album, compilation or other publication. Use confirmed artist identities and credits with comparable interpreted titles. Song associations, chronology, duration and ISRCs can help a listener judge the comparison. Conflicting version or performance evidence makes the equivalence path inappropriate. Duration differences alone do not settle equivalence. Require explicit confirmation of any uncertain source link before admission, retain both publication references and preserve the earliest supported publication. An already admitted pair uses the existing reconciliation journal. All verified memberships and recording-first listening projections continue to apply.

Recording search and verified edition slots supply complementary candidates. The reported album caption guides discovery, including a scoped retry of failed edition lookups. It does not establish a preferred catalog publication or a release admission requirement. A checked compilation can identify a recording whose original publication is a different release. Keep the reported caption, recording identity, source-specific publication dates, and catalog decisions separate.

## Example: one surface, different recordings

The surface `Radiohead / The Bends / Fake Plastic Trees` is explicitly assigned by a listener to the studio recording. Friday's scrobble inherits that recording. The listener knows Sunday's identical surface was a live performance and explicitly assigns **Sunday's scrobble** to the live recording. When Muzeum later updates the surface assessment or the listener changes their surface default, Friday follows the current surface default while Sunday's manual live assignment remains untouched. The same surface for another listener receives independent interpretation; the first listener's choice is candidate evidence only.

## Future resolution decision journal (not P1.3a implementation)

**REC-016 — Explain meaningful decision points.** Eventually expose a listener-visible, durable review trail of new evidence, competing candidates, automatic decisions and reassessments, confidence changes, disagreement with protected manual choices, and user responses. Distinguish an actual change already applied from a **suggestion requiring confirmation**. Preserve evidence references, timing, actor, algorithm version, scope, reasons and outcome without leaking other listeners' private data.

**REC-017 — Explicit scope at confirmation.** Recording Review defaults to **Resolve N observations**, establishing or revising the listener’s assignment for matching plays that inherit the group decision and for future exact matches. **Resolve only this observation** is a secondary action in the same review. Group confirmation preserves existing individual overrides. **Dismiss/defer** makes no effective change and retains the review event. Provide a separate action to return an exception or surface decision to automatic inheritance. User confirmation, dismissal, reversal and override are auditable; historical entries are not erased.

**REC-018 — Preserve future journal affordances now.** P1.3a needs durable, correctly scoped assessments, suggestions, candidate/evidence provenance, decision modes and histories that could support this UI later. **Do not build the interactive journal, notification feed, or its Apply-to-all/Only-this-time controls in P1.3a.** Schedule user-facing review and corrections in P1.3b or a subsequent numbered refinement after agreement on interaction design.

## Spotify compatibility (deferred)

**REC-009 — Support optional provider mappings.** One MusicBrainz recording may correspond to multiple Spotify track IDs, and a Spotify track ID is not the canonical identity. Record provider, identifier, match evidence and optionally a preferred playable equivalent with provenance. Spotify lookup, authorization and playlist export are later milestones. Muzeum playlists, when implemented, consist of ordered Muzeum recording references independently of Spotify.

Preserve the source MusicBrainz recording identity on each verified release track slot. Edition comparison may use corroborated equivalence without changing recording assignments or treating the source ID as the canonical recording ID. A source comparison alone does not authorize merging a listener-confirmed canonical identity. On listener confirmation, Muzeum may link corroborated source MBIDs to a single canonical recording. Clean and explicit versions require corroboration beyond title and length, such as a provider edit relationship or verified matching release programs with unchanged recording anchors and labeled edit pairs. Keep source descriptions, credits, and the compared evidence. Append revisions with an expected decision head. Revisions may change future lookup and source-slot pointers while historic listening decisions retain their original canonical references.


## Example

Recording confirmation reuses verified canonical release membership or establishes it through explicit admission in the same transaction. The matching surface inherits the decision, subject to individual observation overrides. Unverified membership leaves confirmation pending.

Last.fm may deliver the same studio performance under multiple title spellings, with or without album text. If evidence supports the same canonical recording, aggregate the plays under that recording. If a similarly named live performance appears, treat it as a distinct candidate until established otherwise. Verifying a new release membership preserves the recording identity and its observations.

## Open questions requiring evidence or user decision

- Automatic investigation-group compatibility and normalization beyond the authoritative exact artist/album/track surface tuple; group evidence may include MBID claims without redefining surface equality.
- Confidence representation, validation dataset, and automatic-acceptance thresholds.
- Handling recordings with multiple credited artists, covers, remixes, medleys and uncertain durations.
- Which MusicBrainz relationships and Discogs evidence are reliable enough to establish a collection's track-to-recording membership.
- How Spotify track matching and territory availability will work when implemented.

## Revision history

- 2026-12-03: Defined provider-independent admission, prior identity reuse, and explicit listener confirmation.

- 2026-11-19: Retired new Discogs API investigation under #26. Preserve prior Discogs evidence and record its original provider.

- 2026-11-17: Added persistent user-scoped exact-surface defaults, immutable per-scrobble manual exceptions, cross-user evidence boundaries, and deferred resolution decision journal with explicit action scope.

- 2026-11-17: Initial consolidated recording identity and candidate-resolution policy.

## Song-only resolution

A Song identifies the musical work across studio, live, acoustic, remix, demo, edit, rerecording and other realizations. Recording remains independently identified. Explicit source-backed Song association can be corrected through the relationship journal. Song-only confirmation accepts the Song with Recording unspecified and blocks a more specific inherited assignment. Individual decisions retain precedence over surface decisions and reassessments. The Plays Unresolved filter excludes accepted song-only plays.

An ordinary verified recording confirmation may establish its own Song when the credited identity is known and there is no supported existing Song candidate. An existing Song suggestion requires explicit confirmation within that same resolution. Compare checked recording membership, canonical artist credits and interpreted titles, and retain Work relationships as corroboration or contradictory evidence. A suggested or accepted Song association leaves the recording identity and the specific per-play recording decision independent. The Play page offers only recordings already admitted to the catalog and currently associated with its effective Song.

## Reconciliation of existing Recordings

An authorized operator may explicitly reconcile an evidence-backed set of existing Recordings through the catalog reconciliation journal. Keep Recordings, source identifiers and slot evidence available. A Song association never confers recording equivalence. Conflicting Song associations require separate review. Each active set has one survivor. Successive reconciliations are reversible from the latest applicable decision. Reversal restores the preceding projection without changing any Play decision target. Version descriptions are optional, independently journaled Muzeum metadata. They do not replace source disambiguation or title.

### Featured credit evidence

Interpret featured credit separately from recording title and version. Match the observed lead to credited identity using verified identifiers when available. Verify named guests against distinct credit entries and their aliases. Interpret separators in the context of candidate credit names so an artist name containing a conjunction can stay intact. Preserve the exact reported strings, ordered credits and join phrases. Missing and contradictory credit evidence remain distinct. A supported credit presentation does not establish recording equivalence or release membership.

### MusicBrainz contribution

An incomplete investigation establishes a limit on checked evidence. Listener-initiated external research can identify a publication to investigate or support an editorial contribution. Preserve the source, attribution, edition, and date precision of each claim. A prepared draft and a returned MusicBrainz release identifier are leads for verification. Normal recording identity, complete ordered edition evidence, and explicit confirmation govern canonical admission.

**REC-021 — Native attribution.** Logging a canonical Recording is explicit private attribution for that capture. It creates no catalog entities or resolution surface and does not teach provider identity, alter another listener's assignment, or resolve imported observations. Preserve manual MBID and provider-independent investigations as separate sources of reusable catalog knowledge.

**REC-024 — Suggested resolution work.** The personal Resolution dashboard ranks wholly unresolved surfaces using versioned, deterministic local evidence. Related observations and catalog names can help choose what to investigate. They do not establish an identity or authorize a decision. A prior unsuccessful investigation does not return to the suggestions until relevant evidence changes. The complete inventory and decision workflow remain accessible. See [dashboard recommendation rules](../v0.11.3/personal-resolution-dashboard.md).
