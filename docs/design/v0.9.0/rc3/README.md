# v0.9.0-rc.3 investigation status and live progress

Production Pigs assessment 481 retained the official complete 16-track Cypress Hill original. Work 360 was marked incomplete because it aggregated publication histories for the selected studio recording and other plausible recordings. A second edition of the verified album returned HTTP 503, some appearance browses were incomplete, and the unrelated Nova en 25 CD compilation candidate failed tracklist validation. Displaying the aggregate failure verbatim made it look as if the original being offered for confirmation had an empty or invalid tracklist.

The status uses the same selected-recording confirmation plan as the action. A reviewable proposal or reusable verified membership takes priority, with a separate summary of unfinished appearance, edition, or candidate research. Other candidates’ validation errors remain in the underlying evidence. Without usable membership or a proposal, incomplete and retry states retain their failure details.

The counter measures distinct provider results successfully checked in one investigation. A successful fresh result and the first reuse of a valid cached result each count once for that investigation. Successful empty query responses count as checked results. Failed requests, pacing waits, redirects, HTTP 404s, repeated accesses using the same cache key, and UI refreshes contribute nothing. Work stores the checked cache keys in its existing context, with the active lease held for updates. A later retry of the same work resumes the count. An explicit new investigation has a new count.

Existing investigation Turbo streams replace only the counter. This adds no MusicBrainz calls, background jobs, or polling. State changes still use the existing status live region. Count changes use a non-live span, and the retained count can be inspected during cooldown and on completion.

## Qualification

- [Protected PR](https://github.com/harvj/muzeum/pull/76)
- [Exact release CI](https://github.com/harvj/muzeum/actions/runs/46332597082)
- [Disposable Linux rollback](https://github.com/harvj/muzeum/actions/runs/46332600067)
- [Shared Chromium live counter and readiness report](chromium/live-progress.json)
- [Standard Auth and catalog acceptance](chromium/native-auth.json)

The focused native Auth probe used the sealed candidate and a deterministic provider transport. It observed 0, 1, and 2 on the subscribed page, with one replay of the first result. Both desktop and mobile render the counter in both color schemes. The explicit reconnect step validates the existing completion catch-up and preserved total of 2. The standard suite separately verifies logout and protection of private pages.

Production activation and read-only checks passed. Final v0.9.0 remains unpublished.

Final v0.9.0 was published at the deployed SHA. Production metadata was synchronized with the running release directory and service processes unchanged. See [final verification](final-publication.txt) and [unchanged data fingerprints](final-production-fingerprints.txt).
