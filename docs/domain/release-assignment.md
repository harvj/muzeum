# Per-play release assignment policy

Status: **Authoritative semantics; algorithmic thresholds remain open.** See [principles](principles.md), [recording resolution](recording-resolution.md), and [listening statistics](listening-statistics.md).

Edition and track identifiers belong to their source. An absent external ID does not prevent retaining an attributable, complete ordered program. Identify each source slot by its checked edition and position, retain its original credits and dates and link the verified membership to Muzeum internal identities. Physical format and digital distribution do not change the publication qualification standard.

## Release listening context (v0.5.0)

**REL-001 — Membership defines the release history.** A recording can belong to multiple verified release collections. Each release contributes the distinct effective observations resolved to its member recordings regardless of the Last.fm album string. For multiple releases, count the union of observations. This history does not identify which edition played.

**REL-014 — Admission follows corroborated recording membership.** Confirmation may admit one supported original context when the recording has no verified membership in an admitted release. With a verified membership already present, confirmation admits zero new releases. Background enrichment from confirmation may update recording evidence and credits. Other releases require a separate catalog operation. Retaining a complete alternate source configuration does not admit shared catalog membership. An independently issued adjacent program requires explicit admission, and a same-group sibling additionally requires verified distinct-program evidence and the existing conflicting-group review. Admission and ranking eligibility are independent. Reuse equivalent editions with matching ordered recording membership; check uncertain or conflicting collections separately and leave unresolved memberships pending. Keep the provider edition identifiers as evidence. Never recursively traverse the releases of imported tracks.

Recording identity, publication, collection membership, and source observation are independent. When a MusicBrainz association exists, lookup may start from that recording MBID and browse its release relationships within the provider budget. Independently checked publications may establish membership using their own provenance and ordered program. A checked, qualified dated appearance may establish the earliest verified publication, even if it belongs to a different collection. Recording/session dates use separate evidence. An observed album caption may help discover candidates and never limits their publication history. A compilation or reissue can support an appearance without defining the original program. Equivalent original sequences have one representative. Materially different sequences require a choice. When evidence is incomplete, keep the history pending and preserve verified context already retained. During Resolution, admit only edition-specific additions explicitly selected from verified evidence.

For original-album construction, independent recording identity and verified edition appearances are separate evidence. Compare complete qualified editions at the release group's first publication date. Prefer an independently verified original sequence over an edition that appends bonus recordings. Equivalent sequences use a deterministic representative, preferring a supported artist-country match before presentation metadata such as format and packaging. Catalog the exact selected tracklist and retain its external edition identifiers when available. Conflicting original sequences require explicit selection. Later verified additions retain their own appearance and publication evidence.

**REL-015 — Keep source and interpretation separate.** Importing release tracks does not create observations. Preserve the immutable Last.fm input and effective recording override precedence. Each release retains its title, date and ordered tracks. Muzeum does not designate a primary release for listening attribution.

**REL-016 — Construct the musical collection from evidence.** Treat MusicBrainz editions as provenance for title, credits, dates, track order, and recording appearances. Construct the original published sequence from one authentic edition when sufficiently supported. Where credible editions disagree, require selection of a musical configuration. Show its complete tracklist from 1 to N, highlight the recording under review at its verified position, and annotate differences in the sequence. Group verified sources within the same release group when the recording identities agree in one continuous ordered sequence and known mixes agree. When aligned tracks differ solely by corroborated clean and explicit source variants, present one musical configuration and keep each source recording ID in evidence. Configuration grouping does not establish identical audio or revise any recording identity decision. Muzeum numbers the flattened sequence from 1 to N across all media. Physical media boundaries, original medium and slot numbers, format, country, packaging, and distribution remain source evidence. Use one deterministic verified edition to store the selected configuration, and retain supporting external edition identifiers when available. Preserve the complete source track order, each available external recording identifier, and source date precision in immutable configuration snapshots. An append-only listener choice selects the displayed order, release listening membership, and effective catalog date. The admitted base remains the fallback. Compare the other verified editions against the selected base by corroborated recording identity, retaining distinct additional tracks and edition positions separately and leaving uncertain matches available for review. A source-edition appearance alone grants no canonical membership. Canonical release pages show admitted recordings only. Review unadmitted appearances and complete alternate source tracklists in Resolution. An additional recording may be admitted through explicit selection in the Resolution preview for a verified later edition of the same collection or through a separate, source-specific admission action. An admission does not select the track for listening totals or admit its edition as another canonical release. Retain verified appearances as evidence independently of admission. An explicit reclassification may withdraw provisional membership after a verified original canonical tracklist already contains the same recording. Journal the previous membership and destination revision. Keep source appearances and listening decisions as history. Never backdate additions or infer the edition played. Apply [STAT-003](listening-statistics.md#definitions) to release totals and retain the admitted membership regardless of the listener’s accounting preference. Resolve independent recording identity even while construction is pending. Soundtrack, Compilation, Various Artists and other source classifications describe the publication and do not disqualify it from explicit review. Verify publication provenance, the complete program and the recording's membership before making an admission proposal. Keep publication-level and recording-level artist credits separate.

**REL-018 — Publication legitimacy is an evidentiary conclusion.** MusicBrainz release status contributes evidence. Official status alone does not establish eligibility. Missing status provides no evidence for or against legitimacy and does not require an extra source when the edition metadata, credits and complete ordered program support the publication. Conflicting provider assertions remain visible for review and can be weighed against attributable artist, label, publisher or documented listener evidence. Corroboration must identify the specific edition and program, including credits, title, date where known and track order. Retain the original status, checked sources, retrieval dates and Muzeum's conclusion separately. Exact recording membership, a complete verified tracklist and explicit listener confirmation remain required.

Use one authentic representative release and copy its complete ordered source sequence. Each new slot retains source recording and track identifiers when available, plus the original title, duration and credits independently of the canonical recording it points to. Keep the representative release's source evidence even if a later decision maps another recording MBID to the same canonical recording.

Compare ordered musical tracks using source recording identity, titles, credited artists, durations, versions, and available corroboration. Distinct recording MBIDs are insufficient evidence of different music. Compatible matching metadata plus a shared ISRC or identical source track MBID can corroborate an equivalent comparison. A look-alike with insufficient corroboration stays uncertain. Retain competing original programs and uncertain matches as evidence. Additional edition tracks require a meaningful difference from the selected base. Representative selection weighs chronology, edition status, artist origin, country, and edition evidence together and leaves conflicts for review.


Each canonical release has one designated MusicBrainz reference edition supplying its authoritative tracklist. A verified configuration can explicitly change that reference with the previous reference retained in history. An alternative source or an explicit recording-equivalence decision retains provenance without replacing or mixing the reference edition’s source recording IDs.

**REL-017 — Independent chronology.** Preserve recording date, canonical publication date, recording first publication, and specific edition appearances as distinct facts. Retain unknown dates and source precision, including ranges. A publication date cannot establish when a performance was captured. A release-group date alone does not establish the appearance of a particular recording. Distinguish earliest verified publications, later appearances and unresolved precedence. Overlapping date ranges and unverified earlier evidence remain open for review.

The sections below describe the deferred per-play credit proposal. It does not govern v0.5.0 release histories or combined totals.

## Default evidence and chronology

**REL-004 — Surrounding listens are strong evidence.** Analyze neighboring plays in both directions, including chronological proximity, plausible duration/gaps, contiguous or nearly contiguous track positions, intervening songs, and shared release membership. A coherent sequence may outweigh an isolated recording's fallback release. A partial album sequence can suffice; do not require listening to a complete album.

**REL-005 — Source album metadata is evidence, not command.** Last.fm's reported album may reflect the listened collection and should inform defaults, particularly when neighbors corroborate it. It may be missing, inaccurate or inconsistent; do not force it over compelling contrary session evidence. Explicit listener selection is different from unverified source album text.

**REL-006 — Country-of-origin chronology.** When choosing a default release in the absence of persuasive listening context, prioritize the earliest qualifying appearance **in the artist's country of origin** rather than an earlier foreign release. Prefer a suitable original album collection over an earlier single when the song later appears on that album. Physical format/remaster is not the criterion. Do not silently choose a country for ambiguous artist origins; record uncertainty.

**REL-007 — Collections reflect experience.** A listener may credit a greatest-hits album or other compilation when that is what they experienced, regardless of the song's earliest appearance. Release identity is about song collection/ordering, not CD versus vinyl or remaster. Provider releases/masters/groups are evidence to reconcile, not unquestioned Muzeum identities.

**REL-008 — No arbitrary cutoff is yet established.** The exact time interval in which a later album supersedes an earlier single, and fallback when no domestic album exists, remain open. Do not invent a five-year rule or other threshold. Likewise, EP/album/compilation treatment requires explicit policy review.

**REL-020 — Canonical publication date precision.** Establish the canonical release date using qualifying editions of the same publication independently of the selected core tracklist. When supported date intervals overlap, display the earliest date at the strongest supported precision and retain the other assertions and the uncertainty about precedence. A precisely dated reissue cannot displace a demonstrably earlier partial date. An independently issued single supplies its own publication chronology. Record later canonical date refinements in catalog history while retaining the core tracklist, edition dates and listening decisions.

## Background interpretation and history

Verified canonical release membership is required for recording confirmation. A checked source appearance supplies evidence for explicit admission. Retaining configuration evidence or setting a listener preference does not create canonical membership.

Retained provider responses and verified edition tracklists can be re-evaluated under newer policy. Version derived publication conclusions against the investigation and qualification logic. Reassessment writes a new result and leaves the evidence and conclusions of historical assessments intact.

**REL-009 — Confidence belongs to an assessment.** Every evaluation records the available evidence, competing release candidates, uncertainty/confidence, policy/algorithm version, actor and timestamp. New evidence can strengthen confidence without changing the credited release.

**REL-010 — Reassess affected context.** A background worker may reconsider a bounded neighborhood when later completed scrobbles arrive, a recording is resolved, source/provider metadata improves, or the listener changes a relevant assignment. Reevaluate nearby plays rather than repeatedly rescanning the entire archive.

**REL-011 — Changes require justification and stability.** Automatically revise effective credit only when new evidence materially supports a different candidate. Avoid oscillation between similarly supported choices. Numeric thresholds and cooldowns are implementation proposals to be validated, not established product policy.

**REL-012 — Append-only decision history.** Every effective assignment or reassignment records the prior and new credited release (including unresolved), actor (user or named worker), reason, evidence/assessment reference, time, and scope. Keep previous decisions. User-visible history supports reviewing, reverting and overriding. Restoring a past selection creates a new entry; it never erases later history. User overrides must never be silently overwritten.

**REL-013 — Reassignment is not a new play.** A change transfers release-ranking credit, including associated listening-time credit, without altering the immutable observation, canonical recording or recording play count. Rebuild derived statistics from current effective interpretations.

## Worked example: The Bends

A listener hears Radiohead's **High and Dry → Fake Plastic Trees → Bones** in order, with plausible gaps. This is strong evidence of an album sequence from *The Bends*, even if a standalone listen to *Fake Plastic Trees* might otherwise have a different default.

- Initially, each completed play may receive a provisional default.
- As subsequent plays arrive, a worker reassesses the small sequence and may credit those plays to *The Bends*.
- The assessment can change confidence without changing the effective credit.
- The listener may override one play to the *Fake Plastic Trees* single; that one play's credit changes, but its recording identity and play count do not.
- The override remains in effect across future automated reassessments unless the listener restores automatic management.
- Both *The Bends* and the single still show the recording's full listening history through membership.

## Open questions

- How to determine artist origin for collaborations, transnational acts, and uncertain country records.
- What qualifies as an album for the single-to-album preference; EPs, compilations, non-album tracks, and domestic-versus-foreign fallbacks.
- How to disambiguate multiple collections with near-identical tracks and different ordering.
- Minimum evidence for a session inference; time-gap, track-order and confidence thresholds.
- Whether and how a user can set an ongoing preference for future plays.
- Whether credit can be explicitly 'none' by user choice in addition to unresolved automation.

## Revision history

- 2026-12-03: Separated checked edition programs from optional external edition and track identifiers.

- v0.6.0: Clarified that edition evidence supports canonical release construction while recording, publication, and edition dates remain separate assertions.

- 2026-11-17: Clarified deliberate release admission, bounded full-tracklist enrichment and separation from per-play release credit.

- 2026-11-17: Initial policy for session inference, origin-country chronology, per-play credit and append-only reassessment.

### Verified configurations and adjacent programs

REL-014 applies to catalog admission. Retaining a complete verified source
edition under an existing canonical release admits no shared track membership.
An independently issued adjacent program requires explicit admission. A
same-group sibling additionally requires corroborated distinct-program evidence
and must pass the existing conflicting-group review. An extra disc alone does
not establish a distinct program.

REL-016 also permits multiple immutable ordered source configurations under one
canonical release. An append-only listener preference selects the tracklist,
effective release date and release listening membership. It never identifies
the edition played, changes shared admission, or revises a confirmed recording.
No preference means the admitted base remains operative. Source snapshots retain
date precision. An unknown preferred date stays unknown, even if the admitted
base date is known. A date filter matches partial evidence only when its full
possible interval falls within the requested range. Sorting uses the earliest
supported bound, with unknown dates last. Shared publication history remains
separate from these listener-scoped projections.

### Reviewed original publications

A later edition supplies evidence. It does not create a canonical release.
Offer verified earlier programs separately with their complete original
tracklists. An explicit resolution decision may also admit edition recordings
under the parent release as unnumbered additional memberships. Retain source
edition and date evidence and keep listening-stat preferences separate.
Corroborated publication history, credits, durations and program evidence
can support a reviewed source mapping. Title alone is insufficient. Preserve
existing identities and require separate review if a source already resolves
to a different canonical recording.

### Contextual short-track review

The v0.8.0 review checks a bounded page of a listener’s release observations. A
proposal needs two consecutive Last.fm observations from the same source
account, an unambiguous one-position gap within one medium of a verified
configuration, and known source track lengths. The missing track must be a
labeled intro or interlude shorter than both neighbors. The elapsed time must
match the first track plus the interlude at the observations’ second
resolution. Tied or intervening observations disqualify the proposal. A
matching gap makes the inference reviewable and leaves playback and the
edition actually heard uncertain. Confirmation and rejection append private
decisions and follow STAT-013.

**Open:** Broader track types, a duration cutoff and any timing tolerance need
evidence before applying them. Opening or closing tracks lack two anchors.

## Song publication lineage

Song-level supported publication evidence may precede the earliest verified publication of a specific recording. Retain source precision and competing precedence. Song association does not imply recording equivalence, publication membership or what a listener heard. Existing release membership and admission rules continue to apply.

### Core program and launch chronology

The earliest verified regional edition and the reviewed core program can differ. Select the core using the checked program and attributable corroboration. Preserve the edition-specific dates and ordered programs as source evidence. A verified bonus track remains a separate optional membership and follows the listener's existing release inclusion preference. A release-group date can corroborate an imprecisely dated edition within the same supported interval, but it cannot establish the recording's membership or remove uncertainty about precedence.

A source edition's territory belongs with that edition's evidence. The canonical program shows a territory only when its geographic scope is explicitly supported. A checked single-country edition cannot itself establish that its program is geographically exclusive.

An expanded reissue can supply exact evidence for an additional recording without changing the canonical base program. Preserve the complete ordered reissue program and its dated edition identity. Explicitly admitted additional recordings participate in release statistics according to the listener's existing inclusion preferences. Recording-session dates and publication dates describe separate events and retain their source and precision.

**REL-021 — Publication side divisions.** Verified side labels and ordered canonical track membership are edition-specific knowledge. A layout may provide capture shortcuts only for the corresponding complete core program. Preserve competing layouts and source evidence. Side choices select recordings and make no assertion about listening medium or edition played.
