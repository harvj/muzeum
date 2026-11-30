# Muzeum v0.9.3 publication verification

- [Stable GitHub release and artifact identity](https://github.com/harvj/muzeum/releases/tag/v0.9.3)
- [Candidate qualification, visual comparison, and rollback identity](rc1)
- [Production deployment history](https://github.com/harvj/muzeum/deployments)

Production deployment 8158854479. Post-publication protected main was `121d9c7a146fc18abe7f77e2ee576f62bf5caadd` and contains the exact stable tag commit.

The release tag, uploaded artifact identity, and running artifact seal agreed. Production readiness and Auth discovery passed. Muzeum web, Solid Queue, and neighboring service process identities and start times matched before and after. Read-only observations, catalog, listener decisions, preferences, and investigation history fingerprints matched. The v0.9.2 rollback seal was verified again.

```text
Synchronized Muzeum v0.9.3 for live revision 1e2dde81942e99bcaaf7dc1696398ffb9844a7ce
Application Shell preflight passed for muzeum at 1e2dde81942e99bcaaf7dc1696398ffb9844a7ce against v2.0.0.
/up HTTP 200
/archive denies anonymous access
/archive/summary denies anonymous access
/resolution denies anonymous access
Verified footer Muzeum v0.9.3
```
