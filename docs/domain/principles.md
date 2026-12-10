# Muzeum domain principles

Status: **Authoritative product policy**, 2026-11-17. These rules describe intended behavior; they do not assert that the behavior has been implemented. Revise in Git alongside product decisions. Read with [recording resolution](recording-resolution.md), [release assignment](release-assignment.md), [listening statistics](listening-statistics.md), and the [roadmap](../roadmap.md).

## Purpose and boundaries

**DOM-001 — Muzeum presents music, not raw scrobbles.** Last.fm supplies immutable observations of listening events. The normal experience centers on canonical artists, releases, recordings and their listening histories. Raw payloads, source discrepancies, and unresolved observations remain available in an appropriate resolution/diagnostic workspace, not as the primary library interface.

**DOM-002 — Source is evidence, interpretation is separate.** Every imported listening observation is a permanent historical record. Never delete an observation, destructively deduplicate it, or rewrite the original timestamp, reported artist, recording or album text, or source provenance. An observation's identity and provenance are not determined by the current canonical mapping. Source import must function with no MusicBrainz, Discogs, or canonical records. Preserve original identifiers and raw-page lineage. Raw HTTP response bodies are a separate dataset with their own storage and contractual questions. Any change to retained raw responses requires separate explicit authorization.

**DOM-003 — Catalog providers supply evidence. Muzeum owns product policy.** Muzeum establishes its own canonicalization, release-selection and accounting rules. A provider's classification is not automatically Muzeum's choice. Preserve source identifiers and the evidence/algorithm version behind each decision. MusicBrainz is the active external catalog provider. Preserve historical Discogs evidence with its original provenance and make no new Discogs API requests.

**DOM-004 — The listener's experience is decisive.** Muzeum makes intelligent automatic interpretations so routine manual organization is unnecessary. A listener can correct the canonical recording of an individual play, and the correction takes precedence over matching-group assignments and automatic policy for that listener.

**DOM-005 — Release identity prioritizes the collection of songs.** Physical media, packaging, barcode, and remaster labels are not primary distinctions. Different song collections and orderings may be meaningfully different even when providers group them together. The listener may explicitly credit a greatest-hits collection when that represents what they heard. Do not assume MusicBrainz release group or Discogs master is always a perfect Muzeum collection identity; preserve evidence and map carefully.

**DOM-006 — Interpretations are revisable and attributable.** Automatic and human assessments record their actor, evidence, policy/algorithm version, timestamp, reason and uncertainty. Changes to effective decisions are append-only and reversible. New evidence may produce a no-change assessment. Reverting appends a new decision; it never erases the past.

**DOM-007 — Shared source does not mean shared private interpretation.** Multiple Muzeum users may associate the same public Last.fm archive. Their own overrides, release credits and personal statistics remain independently scoped. Association is not proof of Last.fm account ownership. Auth at auth.harvj.com remains the only interactive identity provider.

**DOM-008 — One listening event stays one event.** Each verified release context can display a member recording's entire listening history. Counts deduplicate observations within a release and across combined release histories. See [listening statistics](listening-statistics.md).

**DOM-009 — Near-term simplicity.** Prefer reliable, understandable implementation for demonstrated usage and plausible growth below roughly 1,000 users over speculative infrastructure for 10,000. Preserve straightforward paths to scale. Do not confuse benchmark targets with product requirements.

**DOM-010 — Provider independence.** Stable Muzeum IDs identify musical entities. Last.fm provides listening observations, and catalog providers supply identity and publication evidence. Admission does not require a MusicBrainz identifier. Canonical identity verification applies the same standards regardless of the evidence source. Do not invent provider identifiers. Last.fm completed scrobbles should import automatically. A now-playing UI is unnecessary.

## Daily use, purposeful metadata and musical knowledge

**DOM-011 — Choose from the listener's own shelf.** Muzeum's primary everyday purpose is helping listeners explore, remember and choose what to listen to next from music already in their collection/history. "What am I pulling off my shelf next?" is a first-class product question, not merely a deferred streaming recommendation feature. Support useful discovery using available listening frequency, recency, canonical relationships and eventually richer musical characteristics. Do not assume favorite means most scrobbled; make preference/ranking semantics explicit and revisable. Discovery of unfamiliar music may exist later, but is not the defining daily workflow.

**DOM-012 — Deliberate canonical metadata.** Import only fields with a stated purpose in identity verification, relationships, presentation, search, listening analysis or choosing music. Define each field's intended use, provenance, conflict policy and refresh semantics before promoting it into canonical storage. Provider payload availability alone is not a reason to mirror it. Preserve compact audit evidence separately from canonical attributes and respect provider retention/licensing.

**DOM-013 — Repeatable import/refresh.** A canonical artist, release or recording should eventually offer an **Import** action that fetches current MusicBrainz evidence by known identifiers, compares selected fields and safely updates the same Muzeum entity. It must be idempotent against unchanged evidence, preserve import/change history, report contradictions, distinguish absent/unknown from explicit correction or removal, and never silently erase useful metadata. Run bounded background work without duplicate concurrent imports; metadata refresh must not rewrite scrobbles, canonical identity, or protected listener recording/release decisions. The initial UI and service belong to a future numbered milestone, not P1.3a.

**DOM-014 — Queryable musical content.** Eventually model recording contributors (musicians and roles), instruments, and time-bounded musical events (such as solos, entrances, harmonies and transitions) with evidence, uncertainty and optional start/end offsets. Model distinct events and overlapping/coordinated contributions: two successive guitar solos differ from one dual-guitar solo with two participants. Absence of annotation is unknown, not proof of absence. This is a first-class future musical-knowledge capability, not a request to indiscriminately ingest provider fields.

**DOM-015 — Listening history meets musical knowledge.** Support questions such as "Which of my favorite recordings have dual guitar solos?" and "What should I revisit that I haven't played recently?" by intersecting listener-scoped scrobbles, effective canonical interpretations, explicit preferences where available, and musical annotations. Return known coverage/uncertainty rather than claiming unannotated recordings lack a property. Keep the experience focused on choosing music rather than supervising metadata.

## Deliberate canonical catalog growth

**DOM-016 — Resolve into a navigable library.** Artists, Releases and Recordings are first-class top-navigation destinations, including while the library is initially sparse. Recording confirmation requires verified membership in at least one canonical release. Reuse established membership or explicitly admit one supported release in the same transaction. Recording and artist metadata enrichment can continue asynchronously. Import the complete ordered track listing of each admitted release, including recordings not yet scrobbled; these have zero listening observations until independently reported. If the required membership is unverified, retain the assessment and leave the recording unresolved. The investigation need only establish one qualifying release. Existing decisions and observations remain historical evidence.

**DOM-017 — Release admission is selective.** A recording's appearance on a provider release does **not** authorize importing that release. Admit independently supported original albums, singles and EPs that contain the verified recording. An earlier single and subsequent album can both qualify. Do not automatically admit compilations/greatest-hits, foreign/format variants, remasters or reissues solely because they appear in provider relationships. Explicit listener selection or compelling contextual evidence may justify a compilation. Do not invent chronology cutoffs or silently equate provider release groups/masters with Muzeum collections.

**DOM-018 — Bounded, nonrecursive expansion.** After admitting a release, import its complete ordered track listing, recording identities and necessary credited artists, then **stop**. Do not recursively import other releases containing those recordings, their other tracks, or their entire provider relationship graph. Additional releases require deliberate later admission through an explicit Import action or separately justified policy. Keep compact external appearance evidence distinct from admitted canonical Releases. Deduplicate identities and track positions, preserve provenance and make retries idempotent.

**DOM-019 — Catalog membership contributes existing listening observations.** An imported recording may have zero scrobbles. Each verified release history derives its observations from the effective recordings in its ordered track listing. The same observation can contribute to multiple releases, and their combined history counts it once. No import may overwrite explicit listener recording decisions.

**DOM-020 — Profile ownership and publication are distinct.** An administrative association records local ownership provenance separately from provider verification and archive access. Owner consent can be recorded privately. Explicit activation requires current owner consent, a valid owner and grant, and provider approval. Withdrawal preserves audit history, and grant restoration does not reactivate a withdrawn profile. Public browsing projects only the published archive and its catalog context. It confers no mutation rights and exposes no private interpretation history or account settings.

**DOM-021 — One global, media-agnostic catalog.** Artists, Songs, Recordings and Releases are shared across listeners, providers and media. Muzeum is digital-first because its primary evidence is actual listening history. Physical and digital publications have equal standing as evidence. Prioritize identity, chronology, publication history and attribution over exhaustive edition coverage.

**DOM-022 — Check identity before admission.** Consult established Muzeum identities and verified external associations early. Admission requires affirmative identity evidence and a reasonable Muzeum duplicate investigation. External catalog absence, availability and search completeness do not govern admission. Use ordered credits, memberships, chronology, version distinctions and corroborating evidence. Names and durations alone do not establish equivalence. Different provider IDs may identify the same musical entity. Preserve capitalization and reported aliases as evidence. Handle conflicts through explicit reconciliation.

**DOM-023 — Verified associations accumulate.** Keep durable, attributable provider IDs and URLs for each canonical entity. Reuse a verified artist association when another publication names that same provider artist, including as a collaborator. Routine enrichment automatically associates newly established external IDs when affirmative evidence identifies exactly one canonical entity without contradiction. Send competing or contradictory identities to explicit review. Retain internal IDs, historical decisions and memberships. Keep attribution and release inclusion scoped to each listener.

## Product-facing vocabulary

- **Observation / scrobble:** Immutable Last.fm evidence of a listening event.
- **Recording:** Canonical identity for the particular recorded performance heard, optionally associated with one or more verified external recording identities.
- **Release collection:** Muzeum's representation of a particular collection/ordering of songs, supported by catalog release evidence, independent of physical format/remaster.
- **Admitted release:** A deliberately selected canonical collection stored in Muzeum; not every provider release appearance.
- **External release appearance:** Evidence that a recording occurs on a provider release without admitting it to Muzeum's library.
- **Release membership:** A recording appears on a release collection; many-to-many.
- **Release context:** A verified canonical collection whose ordered track listing contains a recording. Its listening history includes observations effectively resolved to the recording.
- **Assessment:** Evidence-based evaluation, possibly without a change.
- **Decision:** Effective selection or revision of an interpretation, with historical attribution.
- **User override:** Explicit listener decision, protected against automatic replacement.

## Policy precedence

These documents supersede contradictory *proposals* in dated P1.0 design notes. They do not supersede current deployed authentication, provenance, security, recovery or import contracts. When policy conflicts with implementation, record the discrepancy and plan a numbered milestone; do not silently rewrite production history.

## Open questions

- How to identify a stable Muzeum release collection when provider release groups/masters contain materially different track lists.
- How to interpret artist country of origin for collaborations, migrations, or artists with no unambiguous country.
- Whether user-level release preferences are needed in addition to individual-play overrides.
- How to handle cases where a single song has multiple distinct recordings with ambiguous source metadata.

**DOM-020 — Musical identity is revisable.** Separate assertions about a recording's musical characteristics, provider metadata, listener color decisions, and predictions. Preserve provenance and uncertainty. A listener's current manual choice takes precedence over automatic predictions. Each entity can have a direct color decision. Releases and recordings without a direct palette inherit the ordered palette of their credited artists when the assigned palettes agree. A conflicting palette leaves the entity neutral. This affects presentation only. It creates no new color decision or listening observation.

## Recording-first listening

Recording is the primary unit of listening attribution, the Plays index, and default listening statistics. A Song relates recorded realizations and supports dedicated Song views and queries. Existing rankings and listening histories retain distinct recording identities, and the release membership and artist attribution rules still govern their respective views. Use Song relationships for recording discovery and individual Play attribution. Recording unspecified retains the Song attribution without assigning recording credit. Count each eligible play once within the applicable aggregate.

## Revision history

- 2026-12-03: Established the shared, media-agnostic catalog and durable verified provider associations.

- v0.6.0: Clarified that edition evidence supports canonical release construction while recording, publication, and edition dates remain separate assertions.

- 2026-11-19: Recorded the #26 decision to retire new Discogs API requests and preserve historical provenance.

- 2026-11-17: Added selective release admission, complete track-list import, bounded nonrecursive catalog growth and first-class canonical navigation.

- 2026-11-17: Made choosing from one's own shelf a primary daily purpose; added purposeful metadata, repeatable imports and future queryable musical-event annotations.

- 2026-11-17: First authoritative consolidation of agreed domain rules. Implementation remains governed by numbered milestones.

### Muzeum Site Art

Muzeum backgrounds remain static across navigation and ordinary use in every theme. The selected Site Art image retains its theme, size, and positioning. Background movement, zoom, panning, parallax, and animated transitions are excluded.

**DOM-025 — Native listening and shared catalog.** Authenticated listeners can browse the same global catalog without a Last.fm association or prior Plays. Native observations, effective attribution, listening statistics, inclusion preferences, display preferences and personal color overrides are scoped to the listener. Last.fm remains an optional import source. Native capture records what was heard and approximately when, regardless of medium.

**DOM-026 — Shared and personal color decisions.** Existing color decisions supply global defaults and retain their provenance. A direct personal palette or deliberate neutral choice takes precedence over global direct colors, followed by inherited effective Artist colors and neutral presentation. Resetting a personal override restores shared and inherited defaults. Clearing personal colors establishes deliberate neutrality. Conflicting assigned Artist palettes remain neutral under DOM-020. Changes to the global stream retain the catalog-curation authorization.

**DOM-027 — Automatic Artist colors.** Positive MusicBrainz genre or reviewed tag evidence establishes effective shared Artist colors. Their presentation, editing, inheritance and statistics use the ordinary shared behavior. Retain the source, rule version, weighted rationale and prior assignments internally. A deliberate shared decision, including leaving an Artist neutral, prevents routine automatic replacement. The explicitly authorized v0.11.1 one-time reset supersedes the recorded historical shared Artist decisions while preserving their rows and provenance. Later deliberate decisions take precedence again. Personal colors remain private and take precedence for that listener. Choose the strongest supported color and a sufficiently supported secondary. Equal scores follow Guide order. Lack of usable evidence leaves the Artist neutral. Acquisition is bounded and asynchronous. See [automatic musical identity](../v0.11.1/automatic-musical-identity.md).

**DOM-028 — At most two defining colors.** The primary color describes the most defining musical characteristic. An optional secondary describes another defining affinity. Apply this limit to new shared and personal decisions and all effective palettes. Preserve historical three-color decisions. Use their first two in existing order and disclose the full previous palette in the applicable identity editor until the authorized listener or curator saves a new decision. Salmon emphasizes power pop, indie rock and emo. Brown emphasizes alternative rock, grunge, classic rock and hard rock. Evaluate related genres by musical characteristics. Weaker additional affinities do not preclude a supported primary or pair.

**DOM-029 — Public catalog aggregates.** The anonymous landing page may publish catalog totals, aggregate resolution coverage over exact imported surfaces, and aggregate effective shared Artist colors. It exposes no account, surface or decision records and excludes personal colors. Canonical entity pages use their existing access rules. Public totals come from a bounded background projection. Historical charts require retained dated measurements. See [public landing aggregates](../v0.11.2/public-landing.md).

**DOM-030 — A digital music shelf.** Muzeum supports exploration, reflection, and resolution. Its everyday listener experience helps people decide what to hear today by exploring and rediscovering their music and understanding their listening history. Catalog construction enriches this experience. Listeners can use their libraries without participating in resolution.

**DOM-031 — Public Guide and private identity editor.** The public Guide explains current listener-facing concepts using stable, cross-linked identifiers and one concept registry. Contextual references preserve the originating workspace. Musical identity editing belongs to an independent authenticated editor. A personal neutral decision explicitly suppresses the entity's shared and inherited palette. Reset appends a decision that restores ordinary precedence, including ongoing inheritance, and preserves history. The personal editor presents the shared default as a reference. Shared maintenance remains separately authorized.
