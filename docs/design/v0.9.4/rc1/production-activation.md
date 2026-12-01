# Production activation stopped before migration

The exact candidate `a6923885639cf26d3ba79631f20f4d73cf036f63` is an ancestor of protected main at merge commit `9ad71962816a594a858a42d4a56c36dc9d12ee5f`. The [sealed candidate](production-staged-artifact.json) passed staging readback and is retained for activation. Published v0.9.3 continues to serve production using the [verified prior artifact](retained-v0.9.3-artifact.json).

GitHub deleted the release branch during protected merge. It was restored at the exact commit. The [required branch check](https://github.com/harvj/muzeum/actions/runs/46539111731) passed on the second attempt after a Selenium inspector lost the document reference in the unchanged Charli tracklist test.

Deployment 8181890147 stopped in the protected prepare phase. The route helper reported **Caddy change refused: Unexpected shared entry point**. Read-only inspection confirmed that the live Caddyfile begins with a global logging options block. The installed guard expects the root entry point to consist of explicit site imports, so it refused the proposed withdrawal. The protected receipt confirmed `withdrawn=false` and `migrating=false`. The Song migration is absent from the production schema history and the new table is absent.

The existing Muzeum catalog, decisions, listener preferences, regression-case assignments, and prior observations matched their predeployment fingerprints. Four additional observations arrived via ordinary ingestion during qualification. Each has its original source fingerprint and an import page. All 77 Vampire plays remain unassigned. Neighboring service process identities were unchanged.

Infrastructure must qualify an updated route guard against the live global options block and the assembled configuration before activation can proceed. Keep the Muzeum-only deployment boundary and the existing encrypted backup, isolated restoration, and readiness gates. The failure occurred before production backup and migration qualification could run for this attempt. Disposable backup, recovery, and post-write rollback evidence is retained separately.

[Post-refusal health checks](post-refusal-health.txt) verified the stable footer, HTTP 200 health, Auth discovery, private-route protection, and active web and worker processes.
