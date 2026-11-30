# v0.9.0-rc.1 acceptance

Candidate `085ca47094d7ef244e117aafb484702baee067dd`.

- [Protected review](https://github.com/harvj/muzeum/pull/74)
- [Exact candidate CI](https://github.com/harvj/muzeum/actions/runs/46323697781)
- [Sealed Linux staging and rollback](https://github.com/harvj/muzeum/actions/runs/46323942795)
- [Shared Chromium and disposable native Auth](chromium/evidence.json)
- [Production research audit and reproducible Rails replays](music-research.md)

Two candidate-run attempts hit a Chrome detached-node error in different existing system tests. Both affected tests passed locally and the protected PR’s full suite passed. See the unchanged candidate run for the subsequent result.

The read-only query in `measurements/repeated.sql` found that the five Pigs HTTP 503 assessments repeated one identical endpoint and query over 37.196 seconds. The five sampled Iron Man and Paula Deen failure rows each represented two distinct requests. The query compares request parameters without exporting them.

Exact candidate CI passed on the third attempt. The signed Shell preflight passed against v2.0.0 and protected main includes the candidate. The merge removed the release ref, which was restored at the same SHA and started the [latest required release CI](https://github.com/harvj/muzeum/actions/runs/46326117527).

Production activation and verification passed. See the [candidate identity](production-artifact.json), [rollback identity](production-rollback-artifact.json), [verification](production-acceptance.txt), and [deployment receipt](production-deployment.txt).
