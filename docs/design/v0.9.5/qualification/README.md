# v0.9.5-rc.1 qualification observations

Candidate 5f22f42af586ae8b2966d1d9afdebd42ed49c192. Disposable sealed inventory SHA-256 e93e33ef065faca184d2be5a53d471f512b0761720f6d7ab8e73f32de4ceecbd.

- [Exact-commit CI](https://github.com/harvj/muzeum/actions/runs/46726552565)
- [Disposable staging and sealed artifact](https://github.com/harvj/muzeum/actions/runs/46727674258)
- Exact local suite recorded 470 examples, zero failures, and 47 opt-in browser examples pending. The PNGs were captured separately from the exact sealed artifact with disposable native Auth.

## Plays request timings

Five warm samples per case against 293,288 disposable observations. The candidate data contained an active reconciliation and a version description. Values are HTTP medians in milliseconds.

| Request | v0.9.4 | Candidate |
| --- | ---: | ---: |
| Latest All | 16.6 | 14.1 |
| Latest Unresolved | 16.7 | 14.0 |
| Previous day | 16.9 | 14.6 |
| Next day | 14.9 | 18.6 |
| Search All | 16.0 | 16.5 |
| Broad substring, Unresolved | 1514.0 | 1549.5 |
| Cursor | 11.0 | 11.6 |
| Return with archive context | 13.9 | 15.3 |

The archive adds one query to check whether an effective recording projection exists.

## Recovery

Encrypted disposable PostgreSQL dumps restored into four new databases. Primary fingerprints matched for 293,288 scrobbles, 236 historical resolution decisions, one reconciliation event, two effective membership rows, and one version description decision. With writes disabled the restored candidate showed a single effective Recording ID. Published v0.9.4 presented the two raw IDs separately. Returning to the writer-disabled candidate restored the effective identity. This was a local recovery rehearsal using disposable encryption material. It does not establish the independently sealed compatible rollback floor required for deployment.
