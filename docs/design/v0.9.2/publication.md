# Muzeum v0.9.2 publication verification

- [Stable GitHub release and artifact identity](https://github.com/harvj/muzeum/releases/tag/v0.9.2)
- [Candidate qualification and rollback identities](rc2)
- [Production deployment receipt](https://github.com/harvj/muzeum/deployments)

Production deployment 8157964227. Post-publication protected main was `67d481429f16ddde1b924b64d85d5a4709a4499b` and contains the exact stable tag commit.

The release tag, uploaded artifact identity, and running artifact seal agreed. Production health and Auth discovery passed. Web, worker, and neighboring service identities and start times matched before and after. Read-only catalog, play, and preference fingerprints matched. Both the rc.1 and v0.9.1 rollback seals were verified again.

```text
Synchronized Muzeum v0.9.2 for live revision 4e5c554b9c6d3ba1864eaf96ac56d42afd38a93e
Application Shell preflight passed for muzeum at 4e5c554b9c6d3ba1864eaf96ac56d42afd38a93e against v2.0.0.
/up HTTP 200
/archive denies anonymous access
/archive/summary denies anonymous access
/resolution denies anonymous access
Verified footer Muzeum v0.9.2
```
