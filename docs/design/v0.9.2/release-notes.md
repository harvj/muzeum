## Changelog

- Plays now follows the heading-free layout of the other catalog indexes. Search stays on the left, with Prev and Next listening-day navigation, direct date selection, and the All/Unresolved toggle on the right. The toolbar wraps on narrow screens.
- The All/Unresolved choice persists for the session. Listening-day navigation skips dates with no matches under the active filters.
- A successful resolution started from Plays returns to the saved search, date, filter, page, and nearby scroll position. When resolving the last matching plays in the current view, the Unresolved list continues to the next older matches. Back to Plays remains available during review.

## Qualification

This release promotes the owner-approved v0.9.2-rc.2 production artifact at `4e5c554b9c6d3ba1864eaf96ac56d42afd38a93e`.

- [Protected-main integration](https://github.com/harvj/muzeum/pull/82)
- [Exact-commit CI](https://github.com/harvj/muzeum/actions/runs/46358296491)
- [Disposable deployment and rollback](https://github.com/harvj/muzeum/actions/runs/46358331158)
- [Chromium screenshots and qualification evidence](https://github.com/harvj/muzeum/tree/evidence/v0.9.2-rc2-plays/docs/design/v0.9.2/rc2)
