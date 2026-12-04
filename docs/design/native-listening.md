# Native listening capture

Start with the published v0.10.4 catalog. Auth OIDC identifies each listener independently of any archive grant. The existing catalog stays global. Effective listening queries authorize imported observations through existing active grants and native observations by their owning listener. Public profile queries remain explicitly constrained to their imported account. Administrative operations retain their existing gates.

## Persistence and recovery

An append-only capture records the submitting listener, a unique retry key, local date and minute, IANA time zone, ordered selection and optional canonical Release. Native observations join the existing Plays table with a capture reference and no Last.fm account. A source check keeps imported and native rows disjoint. The existing effective-attribution projection uses the selected Recording for native observations and continues following Recording reconciliation. No fabricated account, external identifier or media value is necessary.

A correction appends a replacement capture and excludes the prior effective Plays in the same transaction. Reversal similarly appends an event and excludes the previous effective Plays. The capture and its Plays remain immutable. Retries with the same key return the existing capture if the contents agree. New keys allow repeated listening. Imported and native records that resemble each other are separate evidence pending listener review.

## Time

Store UTC instants and retain the entered local minute and time zone. The first play is approximate to the minute. Subsequent starts are estimated only while all preceding selected durations are known. After an unknown duration, following plays share the last computable anchor and are marked as having unknown starts. Selections are played in the chosen order, with no duration added for skipped tracks. Known-duration offsets can cross local midnight. Repeated or nonexistent local minutes around clock changes are rejected until a valid minute is chosen.

## Colors and publication structure

Existing direct color decisions remain the shared stream. New personal decisions are separate by scope and author. Choose personal direct, then global direct, then the matching ordered effective palettes of credited Artists, then neutral. Clearing a personal decision reveals the global direct or inherited effective palette. The shared writer requires an active grant for an administratively established archive ownership. Ordinary archive association does not confer that capability.

Side layouts are immutable edition evidence scoped to a Release. Publish shortcuts only when the ordered slots map to the complete ordinary program. Retain different layouts with their specific source editions, independent of a listener's capture.

The nullable account migration requires a hash-bound production guard review and populated recovery with native observations. The v0.10.4 reader omits native rows and is insufficient as a functional rollback after native capture. Qualify a compatible rollback reader before enabling capture in production. The native-aware reader can run with `MUZEUM_NATIVE_CAPTURE_READ_ONLY=1` to disable writes and retain access to existing Plays, statistics, and provenance.
