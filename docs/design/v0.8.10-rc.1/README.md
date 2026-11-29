# Muzeum v0.8.10-rc.1 acceptance

The play exclusion journal records the actor, original observation ID, and creation time. The unique key is the listener and observation. Last.fm still sees and deduplicates against the immutable observation. The authenticated owner controls the decision, and ordinary list and statistics queries apply the exclusion. The prior v0.8.9 application ignores the journal if rolled back. The journal itself is retained.

The disposable Rails statistics fixture changed the included Plays summary and release history from 3 to 2. The recording and artist each showed 2 plays. Turning off additional-recording inclusion reduced the release total to 0 while both recording plays remained. The Last.fm replay kept the source row and new delivery evidence, and did not restore it to listening history. The request tests exercised a removed pagination cursor, a filtered Turbo update, repeated requests, an unauthenticated request, a forged request, and another listener with a read grant.

Shared Chromium tested desktop hover and keyboard focus, visible mobile controls, cancellation in both themes, and confirmation against disposable observations. The filtered result updated from two rows to one. The included summary changed from 167 to 166. Screenshots and a limited action trace are retained here. Native authentication secrets and raw browser network traces stay outside Git.

- [Exact candidate CI](https://github.com/harvj/muzeum/actions/runs/46315376789)
- [Disposable activation and v0.8.9 rollback](https://github.com/harvj/muzeum/actions/runs/46315416671)
- [Protected main review](https://github.com/harvj/muzeum/pull/72)

A post-logout interactive-navigation check timed out in the initial exact browser run. The passing repeat checked the disposable session ledger and direct private requests. The final replay found zero active sessions, no session cookie, and denied protected requests.
