# Tithe additional recording admission

The read-only production audit used assessment 359 for Resolution 293231.
The checked official 12-track original, launch-day 14-track edition and 2021
18-track deluxe edition share release group
`072148a8-16ce-4a50-ab15-19c3ea1c1aec`.
The original sequence remains 12 tracks. Four verified additional recordings
from the later edition are eligible for explicit selection.

- Your Petty Pretty Things
- Tommy Gentle
- How You’re Bound
- Neverending

Past Is Past and Walk ’Em With Grace have distinct uncorroborated recording
identities across the checked editions. Those tracks remain reviewable evidence.

Commit `612c15c` separated historical edition-stat controls and explicit
canonical membership, narrowing construction to admit only the recording being
resolved. The current provenance partial surfaces checked appearances as
evidence links. This candidate adds an explicit admission selection to the
existing Resolution transaction. The canonical release's listener-stat control
continues to govern listening inclusion for an admitted recording.

The request regression submitted a valid checked source together with an
invalid source and verified complete rollback. It then submitted one valid
source and verified 12 base tracks, one additional membership, one decision,
an unchanged observation payload, and a separate unchecked listening-stat
control.

- [Protected PR](https://github.com/harvj/muzeum/pull/59)
- [Exact-SHA CI](https://github.com/harvj/muzeum/actions/runs/46209098549)
- [Disposable Linux rehearsal](https://github.com/harvj/muzeum/actions/runs/46209100940)

Shared Chromium with disposable native Auth passed all 14 steps on the sealed
candidate. Desktop and mobile screenshots show the admission selection. The
canonical release screenshot shows the admitted recording and its independent
listening-stat control. The first full run passed the Tithe step and timed out
at logout. An exact-artifact rerun passed logout and private-route checks.

## Production activation

GitHub deployment 8138321401 succeeded for exact source SHA
`7a6a4c0e2d87fa9593ea1e82ef540d776fb3fcb4`. Protected main at
`38f511fde5f3517ac96b3a5cabe48d601bf2188b` contains that SHA. The independently
verified production artifact digest is
`ec272b8d42d4fafe678f176241e72f22e78cccfe71d6e742c44fc841f4bf9870`.

Production smoke checks verified the rc.2 footer, HTTP 200 from `/up`,
web and Solid Queue health, Auth discovery, private-route protection, and
neighboring service isolation. Catalog and observation fingerprints and
listener preferences matched the baseline. Tithe's nine observations remained
unresolved. The sealed rc.1 rollback target remained available. No migrations
were needed. Browser confirmation ran on the disposable catalog.
