# Muzeum agent instructions

Muzeum is a Rails 8 application with its own independent production deployment. Before proposing or implementing work, read **docs/roadmap.md** and the authoritative product specifications in **docs/domain/**:

- [Principles](docs/domain/principles.md)
- [Recording resolution](docs/domain/recording-resolution.md)
- [Release assignment](docs/domain/release-assignment.md)
- [Listening statistics](docs/domain/listening-statistics.md)

## Authority and change discipline

1. The domain documents define intended product behavior; they do not imply a feature has already shipped. Dated P1.0 proposals are historical, especially their superseded local-password design. Existing production source immutability, Auth OIDC and recovery contracts remain binding.
2. When requirements are uncertain, record an **Open** question rather than silently inventing thresholds, album cutoffs, provider semantics or identity equivalences. Propose a concrete decision to the operator when needed.
3. If a requested implementation would contradict a domain rule, explicitly flag the conflict and seek a policy revision first. Update affected domain documents, examples, tests and numbered roadmap together when a decision is revised; preserve revision history in Git.
4. Keep source observations separate from canonical interpretation and from derived statistics. Do not change immutable Last.fm evidence or overwrite user decisions. Treat source account associations as public archive access, not proof of ownership.
5. MusicBrainz supplies new external catalog evidence. Discogs API evidence is historical and retains its provenance. Muzeum owns the resolution policy. Spotify lookup and playlist export are deferred. Do not let provider outages block ingestion.
6. Recording resolution uses exact observed artist/album/track surface identity. A listener's manual surface assignment governs all inherited past/future matching scrobbles; a manual per-scrobble override always takes precedence and automation must never overwrite it. Other users' choices inform evidence only, not authoritative mappings. Preserve assessments and suggestions for a future Apply-to-all / Only-this-time / Dismiss decision journal, but do not implement that UI in P1.3a. Retain historical Discogs evidence without new Discogs API requests. Keep provider secrets out of source and logs.
7. The primary user experience is canonical artists, releases and recordings, not raw scrobbles. Release membership controls visibility; per-play credited release controls disjoint release rankings. Explicit user overrides take precedence over automated reassessment.
8. Muzeum's primary daily value is helping listeners choose and rediscover music from their own shelf. Prioritize useful Explore/Remember/Choose experiences with existing evidence; do not equate this with generic streaming recommendations. Canonical metadata must have a documented use, provenance and refresh/conflict policy; future Import actions should safely refresh existing artists/releases/recordings, not mirror provider payloads. Preserve future contributor/instrument/timestamped-event queries (including distinct vs dual guitar solos) without prematurely implementing them. A Last.fm scrobble is authoritative as a reported observation, not proof of full playback or hearing any timestamped passage.
9. Canonical Artists, Releases and Recordings belong in top navigation beginning with P1.3b. Explicit recording resolution should safely enrich verified credited artists and **one justified admitted release** with its complete ordered track listing (including unplayed recordings), or leave the release pending if uncertain. Release admission is deliberate: prefer contextually relevant original collections, do not automatically import every compilation/reissue/edition, and **never recursively traverse releases of imported tracks**. Other releases require explicit or independently justified admission. External appearance evidence is not canonical release membership; membership never fabricates scrobbles or assigns per-play release credit. Follow DOM-016–DOM-019 and REL-014–REL-015.
10. Prefer measured near-term needs over speculative 10,000-account architecture. Preserve simple, safe paths to later scaling.

## Engineering and deployment

- Maintain independently deployable Muzeum web/worker/services. Never restart, redeploy or disrupt CE, Auth, Remote Gaming or other applications as a side effect.
- Preserve existing auth.harvj.com OIDC login, single identity/MFA, scoped access, and current operational security boundaries. Do not add local passwords or alternative identity mechanisms.
- All timestamps are stored in UTC and presented in browser-local time.
- Use Rails-native/Hotwire interfaces and retain Muzeum's limestone/onyx environmental design and shared harvj navigation conventions. The legacy Muzeus repo is a one-time UI reference, not a code or data migration source.
- Make relevant small legibility improvements without widening milestone scope.
- Keep the canonical roadmap numbered and current. Only the next 2–3 milestones should be treated as relatively firm.
- Run appropriate tests, security checks and CI; report outcomes and meaningful limitations. Production schema changes require hash-matched reviewed additive migrations, fresh encrypted backup and isolated four-database recovery evidence. Preserve original source and interpretation history.
- **Never deploy, restart production services, enable a new scheduler, or create a GitHub release without explicit authorization.** An operator invocation of `cap production deploy` authorizes its reviewed code and ordinary additive migrations; agents must not infer deployment authorization from an implementation request. Commit/push only when requested; report exact SHAs.
- GitHub native Deployments tracks production attempts and verified outcomes; local Capistrano is the sole deployment trigger. Use the operator's local authenticated GitHub CLI, never server-side GitHub credentials. Preserve the reporting outbox on API failure; retry reporting without redeploying or changing an independently verified production result.
- Routine deployments use **`cap production deploy`**, with a clean synchronized local `main`, exact-SHA passing CI, Muzeum-only lock/preflight, automatic reviewed migrations, conditional backup/recovery, and readiness verification. Follow [the deployment workflow](docs/deployment/workflow.md); do not assemble environment approval flags. Destructive data migrations, live restoration, credential rotation, shared-infrastructure changes and privileged-helper changes require separate review/authorization. Never automatically reverse migrations, restore over live data, or fall back to an incompatible release.
- A separately approved stable release branch may use the explicit guarded release workflow from synchronized main. It requires a pinned candidate, baseline and scope review, exact-SHA branch CI, and the same production safeguards. Preflight does not authorize deployment.
- P1.3a recording resolution runs as an explicitly invoked assessment-only pilot on disposable development or staging data. Keep automatic decisions disabled and production resolution workers inactive until separately authorized. Follow the [pilot instructions](docs/p1.3/README.md).
- P1.2 was deployed at `8942bc41ae76f3c4e3d63a20552b0541c5cd3412`; [deployment evidence](docs/p1.2/deployment-2026-11-17.md). P1.1 is an unsafe functional rollback target after source-account cutover. Corrected root-owned deployment helpers are installed and verified by non-deploying production preflight; [activation evidence](docs/deployment/finalization-2026-11-17.md). The first application deployment through this workflow is reserved for the operator and has not been run. Documentation-only changes do not authorize deployment.

## Simple Operations

Follow [Infrastructure Simple Operations v1.2](https://github.com/harvj/infrastructure/blob/main/docs/standards/simple-operations-v1.md). Use one dedicated non-root Unix account per application for deploy and runtime, with independent files, processes, writable directories, and PostgreSQL databases and roles. Restrict SSH and administrative access. Use one established deployment path (Capistrano for existing Rails apps) and one exact-release approval. Keep trusted CI, exact-artifact verification, reviewed migrations, verified backups and restore, health checks, and compatible application-only rollback. Prefer removing or consolidating controls. Explain the concrete need, existing alternatives, replacement, and upkeep before adding complexity. Obtain explicit operator approval for exceptions and new privileged machinery, required gates, persistent services, or authorization systems. Existing approved paths remain usable until individually migrated.

## Design review screenshots

For visual UI changes, retain a concise, representative set of actual browser screenshots under `docs/design/` in the application repository, with a short README and relative image links for GitHub review. Include relevant desktop/mobile and light/dark states; use before/after captures when useful. Temporary `/tmp` screenshots are development artifacts, not final review evidence. Do not add a new CI gate or enforcement mechanism for this convention.

## REL-01 release integrity

Bring the exact qualified release commit into protected GitHub main before
promotion. Preserve ancestry with a merge commit when needed. Muzeum's
protected prepare operation records the ancestry check before withdrawal or
migration. Follow [Infrastructure REL-01](https://github.com/harvj/infrastructure/blob/main/docs/standards/main-branch-release-integrity.md).

## The digital music shelf and Guide

Muzeum supports exploration, reflection and resolution. An ordinary listener should be able to choose what to hear today and rediscover their music without participating in catalog construction.

Review and update affected concepts in `config/guide.yml` whenever listener-facing domain semantics change. Keep concept identifiers and contextual links stable. The Guide describes current behavior. Use the engineering and domain documents for implementation contracts and historical release details.
