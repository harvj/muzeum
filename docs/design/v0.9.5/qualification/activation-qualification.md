# v0.9.5-rc.1 activation qualification

- Candidate commit `797105428c1f05d7255215941d405bff337a3005`
- Production candidate seal `4167271d10850f7a224022e98e63f56fb366bf771659f5b7f6bb5960aa88bdd9`
- Compatible reader commit `5f22f42af586ae8b2966d1d9afdebd42ed49c192`
- Retained production reader seal `fab42001e0503aeaf334a6be31f3fd1920045e696f1c6c0f68ff596ee3f26418`

[Exact SHA CI](https://github.com/harvj/muzeum/actions/runs/46744067114) and both Chromium scenarios passed. The contextual merge scenario exercised the explicit confirmation and Resolution return. The full scenario used disposable native Auth and covered the ordinary workflows. Shell preflight verified the candidate against signed requirements for Shell 2.0.0. [Infrastructure handoff](https://github.com/harvj/infrastructure/issues/63)

[Populated recovery rehearsal](https://github.com/harvj/muzeum/actions/runs/46745795101) restored all four databases from encrypted dumps and compared data and schema. The independent reader and candidate each read the restored histories with reconciliation writes disabled. The systemd switch exercised candidate → reader → candidate. Recording had two plays totaling 800 seconds, Song had two, both releases had two each, and the combined distinct-play count was two. Historical recording targets, description history, source memberships and the neighboring fixture process survived. Published v0.9.4 is only a pre-reconciliation baseline. Use the retained compatible reader with the Muzeum reconciliation write setting disabled for recovery after first use.

## Archive scale

HTTP medians from five warm requests per case on the same 293,288-observation fixture with populated reconciliation.

| Request | v0.9.4 | Exact candidate |
| --- | ---: | ---: |
| Latest All | 13.8 ms | 14.3 ms |
| Latest Unresolved | 14.1 ms | 14.0 ms |
| Previous day | 13.6 ms | 14.4 ms |
| Next day | 15.0 ms | 19.8 ms |
| Search All | 17.7 ms | 16.5 ms |
| Broad Unresolved substring | 1556.3 ms | 1594.9 ms |
| Unresolved pagination | 11.3 ms | 12.7 ms |
| Return after resolution | 14.4 ms | 16.9 ms |
