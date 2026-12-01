# Muzeum v0.9.4 publication

[Stable GitHub release and changelog](https://github.com/harvj/muzeum/releases/tag/v0.9.4) · [Open Plays](https://muzeum.fm/archive)

- Commit `de4b25dc6419b20a4b2022d9bfdb7cc61742844d`.
- Artifact SHA-256 `3c8653cd5e33a837fa6cc593419031a69edb31a6f64a5cac3379b8aa14cc61d1`.
- GitHub deployment 8197787252, verified success status 23608278330.
- Stable tag commit is an ancestor of protected main at `66dbfe56a8409772684a3ad70e40712188f1276a`. [Protected PR](https://github.com/harvj/muzeum/pull/88)

The published artifact identity asset matched the live rc.5 seal. The guarded receipt synchronized the stable footer in place. No application rebuild, redeployment, migration, or service restart occurred. The first synchronization invocation stopped because the local artifact-identity variable was missing. The same published release synchronized successfully after supplying that value.

Before and after checks confirmed HTTP 200 health, private-route protection, Auth discovery, and healthy web and Solid Queue. Production observation, catalog, Song, resolution-assessment, decision and listener-preference fingerprints matched. The Muzeum and neighboring service process identities matched, including Continuum Engine. The retained [rc.4 rollback artifact](rc5/rollback-artifact.json) was reverified.

- [Song and individual Play model](rc1/README.md)
- [Publication selection qualification](rc2/README.md)
- [Archive-scale Plays performance](rc3/README.md)
- [Direct Play attribution, incremental Song recognition, canonical panel, and recording-first qualification](rc4/README.md)
- [Final Song and Resolution Preview presentation](rc5/README.md)
- [Final exact-commit CI](https://github.com/harvj/muzeum/actions/runs/46659908654), [disposable rollback](https://github.com/harvj/muzeum/actions/runs/46659913374), and [signed Shell](rc5/signed-preflight.txt).

Recording equivalence, canonical duration selection and editable recording version descriptions are deferred to v0.9.5.
