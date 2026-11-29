# v0.8.9-rc.5 qualification evidence

The shared Chromium run used the exact sealed candidate with loopback-only disposable native Auth. The final run added a read-only server-side logout check to the browser harness after two intermittent cookie assertions. It measured zero active disposable sessions, an absent session cookie, and exercised anonymous denial of private pages. Application files and the sealed release inventory were unchanged.

- [Exact release CI](https://github.com/harvj/muzeum/actions/runs/46294337832)
- [Disposable activation and retained rollback rehearsal](https://github.com/harvj/muzeum/actions/runs/46294375168)
- [Protected main review](https://github.com/harvj/muzeum/pull/68)
