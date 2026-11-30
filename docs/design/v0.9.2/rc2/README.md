# Muzeum v0.9.2-rc.2 Plays review

Search is left-aligned. The date controls and All/Unresolved toggle are right-aligned, with Prev and Next as the visible day labels. The toolbar wraps to available container width and every control remains reachable on mobile without horizontal overflow.

A successful Resolution confirmation carries the signed archive context back to Plays. Query, date, cursor and filter are restored. The list uses the effective assignment ledger, so all affected plays disappear from Unresolved. The browser restores position relative to surviving rows where available. A fully resolved day continues backward. Failed confirmations preserve the review location, and other Resolution entry points retain their existing behavior.

The disposable Chromium run confirmed Crash and Heartland consecutively from Plays and audited all 23 affected observations. A request regression checked failed confirmation and automatic backward continuation when the current day had no matching unresolved plays. No production resolution was submitted.

- [Exact hosted CI](https://github.com/harvj/muzeum/actions/runs/46358296491)
- [Protected integration](https://github.com/harvj/muzeum/pull/82)
- [Disposable deployment and verified v0.9.1 rollback](https://github.com/harvj/muzeum/actions/runs/46358331158)
- [Desktop and mobile screenshots](chromium)

The exact-SHA pull-request run passed after rerunning an intermittent Selenium failure in the existing Charli tracklist test. The production activation verified the rc.2 footer, `/up`, Auth discovery and access controls, active web and worker services, unchanged production fingerprints, and the retained rc.1 and published v0.9.1 rollback artifacts.

- [Exact pull-request CI](https://github.com/harvj/muzeum/actions/runs/46358301972)
- [Production verification](production-verification.txt)
