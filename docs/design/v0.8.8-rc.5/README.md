# Tithe admission presentation

Rc.5 changes the confirmation markup and scoped stylesheet. The related
EP title and artist share a primary line with its selection control. The
verified date and track count sit directly below, followed by the complete
numbered program. The existing fieldset and legend provide group names for
assistive technology and use restrained, borderless styles.

The three additions use aligned checkbox rows with the edition name and
date beneath each title. A dedicated checkbox column keeps alignment as
text wraps. Existing circular selected styling and visible keyboard focus
remain in use.

The disposable admission test verifies the original album and EP are
admitted with the selected evidence only. No catalog or listening-statistics
code changed.

- [Protected PR](https://github.com/harvj/muzeum/pull/62)
- [Exact-SHA CI](https://github.com/harvj/muzeum/actions/runs/46222133992)
- [Disposable release rehearsal](https://github.com/harvj/muzeum/actions/runs/46222139427)

## Production activation

GitHub deployment 8139951105 activated source
`cc5f8dc7bb70ec48c52528c8d9a6e8a283f9b78e` with production artifact SHA-256
`2a094d259a808c7d0dd48b7d4315c1e3138e06e707aa5c8d246d598d5fcad9dc`.
The scheduled off-host repository check finished successfully before
activation reused the independently sealed artifact. Production smoke checks
verified the rc.5 footer, service health, Auth, private routes, neighboring
applications, and the rc.4 rollback seal. No migration was needed. Production
data fingerprints and all nine unresolved Tithe observations were preserved.
All 14 shared Chromium checks passed on the exact disposable candidate.
