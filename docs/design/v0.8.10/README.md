# Muzeum v0.8.10 final acceptance

The Plays wrapper inherited horizontal scrolling from the shared table style added in commit `7c6e9035` on November 18. Chromium computed vertical overflow as auto and measured a two-pixel overflow in the desktop rc.1 fixture. The correction gives only the Plays wrapper visible overflow so the browser page handles scrolling.

The exact candidate passed the desktop and mobile checks at 1440 and 390 pixels in both themes. The wrapper stayed at scroll position zero and its content fit the viewport width. A disposable removal on a paginated, filtered page kept the page offset at 784 pixels, the filter, and the cursor. Date grouping, keyboard focus, hover and mobile affordances passed.

The first full browser replay timed out on interactive navigation after logout. A repeat on the same sealed artifact measured zero active sessions and denied direct private requests. Chromium retained a stale session cookie, which could not access private data. Application files and production observations were not changed by browser acceptance.

- [Exact release CI](https://github.com/harvj/muzeum/actions/runs/46319568869)
- [Disposable activation and rc.1 rollback](https://github.com/harvj/muzeum/actions/runs/46319655640)
- [Protected main correction](https://github.com/harvj/muzeum/pull/73)
