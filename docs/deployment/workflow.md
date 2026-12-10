# Muzeum single-command deployments

Standing operator convention: **`cap production deploy`** (equivalently `bundle exec cap production deploy` when Bundler is needed). Invoking it authorizes deployment of the reviewed, synchronized local `main` and execution of its reviewed additive migrations. No environment flags or interactive secret prompts are required. Agents still need explicit authorization to invoke a production deployment; implementing code does not imply that authorization.

**Shared Caddy isolation is active.** P1.3b was published at `364996ed0528a9e94a4287255dc7680c3fe39354` through the installed scoped route interface from [harvj/infrastructure](https://github.com/harvj/infrastructure). The operator installs and verifies reviewed privileged helpers before a non-deploying preflight. CI never deploys.

## Normal behavior

1. Require clean local `main`, including untracked files, tracking `origin/main` in `harvj/muzeum`. Fetch with noninteractive SSH and require exact equality; refuse ahead/behind/diverged/detached states. Require the latest `CI` run for that exact commit to have passed. Pin that immutable SHA for Capistrano's Git archive.
2. Verify the installed root helper and inspector match the local reviewed bytes. Acquire a persistent Muzeum-only deployment lock and create an independently retained root-only receipt under `/var/lib/muzeum-deploy/<token>.json`. A second invocation or crash never steals the lock.
3. Check protected credentials/configuration, root-owned helpers, existing independent recovery escrow, existing backup freshness (the established 26-hour limit), disk headroom (the established 8 GiB recovery allowance), service/loopback health, all four database connections, restricted roles/grants, valid indexes/constraints, source triggers and native Solid Queue process heartbeats. Use the existing host backup lock to exclude scheduled backup pauses during each guarded phase; contention fails safely rather than treating a refused backup as success.
4. After preflight, create the native GitHub Deployment and `in_progress` status locally, correlated by SHA/token with the server receipt. If initiation reporting fails, cancel untouched server preparation without withdrawing/restarting services. Then let Capistrano prepare the exact release, link shared configuration, install the locked bundle and build assets. Inspect pending Rails migrations across primary/cache/queue/cable. Require an exact matching review entry for each pending file.
5. For **code only**, retain public availability through preparation, skip fresh capture/recovery drills and migrations, publish, restart only Muzeum web/worker, and verify readiness. The normal systemd restart can briefly interrupt Muzeum requests; no new rolling-service infrastructure is introduced.
6. For **migrations**, check withdrawal eligibility without changing services, then withdraw only Muzeum through the shared infrastructure route interface. Stop its writers only after successful withdrawal. Take and isolated-restore-verify a fresh encrypted four-database backup against the old release. Fingerprint every existing application table's original columns under the SELECT-only backup role, including observations, provenance, identities and interpretation history. Exclude only Rails migration/internal metadata.
7. Persist migration intent immediately before invoking the existing restricted migration OS/database identity; never run migrations with runtime credentials or as PostgreSQL superuser. No reset, seeds, schema replacement on populated databases, down migrations or automatic database restoration. Read-only inspection refuses uninitialized auxiliary databases. The retained migrator's empty-database bootstrap is therefore unreachable in routine deployments. Migrations have a 5-second lock timeout, 120-second statement timeout and bounded process groups; a timeout terminates descendants before returning failure.
8. Before publishing, require no pending migrations, valid schema/indexes/constraints/runtime grants, unchanged original-column fingerprints and unchanged existing source-trigger definitions/functions, index definitions and constraints. Added columns/tables/indexes are allowed; data rewrites or weakened existing protections require a separate procedure.
9. Publish the exact prepared release, restart only Muzeum, and check services, `/up`, database reads and native Supervisor/Dispatcher/Worker/Scheduler heartbeat freshness using Solid Queue's own `process_alive_threshold`. Bounded retries allow normal process startup. For migrated deployments, take another fresh encrypted backup and verify isolated four-database restoration against the published SHA before restoring the public route.
10. Finish Capistrano cleanup, reverify health/current release, retain the completed receipt, then release the deployment lock. Output SHA, migration inventory, backup/recovery references, service verification and outcome. Only after the server records `complete` with passed health, publish GitHub `success` from the local command. A failed attempted deployment reports `failure`; cancelled initiation reports `error`. Releases, migration versions and off-host backup snapshots remain separate audit records.

The helper uses the **installed existing** backup/recovery implementation and the same host lock, repository, protected credentials, escrow, monitoring and scoped databases. It does not provision infrastructure, rotate keys, change timers, or restart CE/Auth/shared Caddy. The infrastructure route interface validates the assembled Caddy configuration under the shared lock and gracefully reloads Caddy after changing the Muzeum site file. It compares the live configuration against a fresh transaction snapshot, so earlier changes to other sites do not invalidate eligibility. Old releases remain subject to Capistrano's five-release retention.

## Release acceptance

Use shared Chromium for authenticated acceptance before deployment. Stage the exact candidate with the existing disposable Capistrano workflow and run the [shared browser scenario](../../spec/browser_acceptance/README.md) with disposable native Auth. Retain the passing report, its source SHA, tree, sealed inventory and archive digest, and sanitized screenshots. Reuse that evidence for the exact candidate during deployment and publication. Verify signed Application Shell requirements through the existing preflight.

Use the normal guarded completion receipt and independently verified **production** artifact identity for live verification. The disposable artifact digest cannot identify a separate production build. Run the public smoke against the verified production identity before publication, then again after publication sync:

```sh
script/smoke-muzeum-release /path/to/verified-production-artifact.json candidate
script/smoke-muzeum-release /path/to/verified-production-artifact.json published
```

The guarded workflow verifies production service health and the running artifact. The HTTP smoke checks the public health endpoint, anonymous denial of private routes, and the appropriate footer. Carry forward the qualified login, MFA, authenticated navigation, and logout results from shared Chromium. The routine deployment needs no signed-in production browser. If a production incident requires authenticated diagnosis and no authorized noninteractive credentials are available, record that limitation and preserve the existing authentication boundary.

## Required post-publication main reconciliation

After the stable GitHub release is published and its tag is verified against the deployed source SHA, check whether that exact commit is an ancestor of GitHub's `main`. If it already is, record that result in the release handoff. Otherwise, open a PR into `main` from the **published tag**. Do not use a release branch that may have advanced past the deployed commit. If the histories conflict, reconcile them on a separate branch from current `main`, merging the published tag into that branch before opening the PR.

Use the normal PR checks and a **merge commit** so the release SHA and existing main-only commits remain ancestors of `main`. After merging, fetch again and verify reachability with `git merge-base --is-ancestor <published-sha> origin/main`. Record the PR and resulting `main` SHA in the release handoff. If the PR is blocked, leave it open and report the pending reconciliation. This GitHub-only step is part of closing out publication and requires no redeployment or additional deployment approval.

## Published version in the footer

The running process pins its own full SHA from its release directory's `REVISION`.
The footer reads the bounded `shared/PUBLISHED_RELEASE` record on each render and
shows its stable tag only if the record's commit exactly matches that running SHA.
Missing, malformed, legacy tag-only and mismatched records omit the tag. A deployment
can precede publication and its preflight does not require a GitHub release. Rails
does not contact GitHub.

After publishing a stable GitHub release, reconcile it using the existing operator
GitHub CLI and Muzeum SSH connection:

```sh
cap production 'muzeum:sync_release[v0.2.1]'
```

Pass the actual published tag for the deployed commit. The task checks the GitHub
release is published and stable and resolves its tag through the exact commit API.
An older ancestor or a tag for another deployment is rejected. The nonprivileged
receiver checks the live revision again just before atomically replacing the shared
SHA/tag record. Any race with a different running release fails closed at the footer
even if the publication was already written. GitHub or SSH failures before writing
leave existing metadata in place. Rerun reconciliation after a delayed or missed
publication. Like Continuum Engine's manual reconciliation, this operation is
separate from deployment. It does not change application files, restart services,
or operate on the deployment lock. It requires the new reader and receiver to have
been deployed once and is explicitly invoked by the operator. The record reflects
the last successful verification; GitHub changes are not detected on page requests.

Auth binds its staged version to the exact revision and reads it at startup.
Continuum Engine independently verifies public release metadata and deployment
identity, persists the publication snapshot, then reads that snapshot in the
dashboard. Muzeum follows the latter synchronization model through its existing
local Capistrano boundary, with an exact SHA footer check like Auth's. No new
GitHub Actions production credential, SSH key, sudo permission or scheduler is
required. [Auth versioning](https://github.com/harvj/auth/blob/main/docs/release-version.md)
and [Continuum Engine release synchronization](https://github.com/harvj/self-funding-engine/blob/main/docs/design/operations-p11/release-sync/README.md)
describe the reference implementations.

## Reviewing an additive migration

Add a reviewed entry to `config/deploy/migrations.json` in the same change as the migration:

```json
{
  "format": 1,
  "migrations": {
    "db/migrate/20261118000000_add_operator_note.rb": {
      "sha256": "<sha256 of the exact reviewed file>",
      "risk": "additive",
      "quiesce": true,
      "review": "<review reference and lock/data-impact assessment>"
    }
  }
}
```

This is a review declaration, **not a static proof that arbitrary Ruby is safe**. Review SQL, lock impact, forward compatibility, runtime grants, source/interpretation preservation, expected duration, concurrent-index failure handling and new schema expectations. All routine migrations use Muzeum-only quiescence and fresh before/after restoration; the deliberate small design avoids per-migration runtime flags and risk-class engines. Use additive schema changes; ship substantive data backfills as separately reviewed bounded work. Hash changes invalidate approval. Already applied historical migrations need no new entry. Cache/cable/queue bootstrap schema version anchors are recognized explicitly; unknown database migration versions are refused.

The ordinary migration verifier preserves existing schema objects and source fingerprints. The one-time v0.6.0 edition-slot index replacement exception has expired.

Destructive/irreversible data migrations, live restoration/cutover, credential rotation, changes to other apps/shared infrastructure, and changes to this privileged helper require separate review/authorization. They cannot be enabled by changing an environment flag or declaring `risk: destructive`.

## Failure recovery without losing data

Every failure retains `active.json`, the token receipt, failed phase, migration intent and safe-state diagnosis. Sensitive subprocess stderr is bounded and root-only. Route failures retain distinct `route-error-*` files referenced by the protected diagnostic. Other command stderr uses `command-last-error` and migration detail uses `/etc/muzeum/migration-last-error`. Never paste protected diagnostics or environment files into public logs. Helper stdout contains references and status only. A disconnected client may leave a phase running. Inspect process groups, the phase lock, database activity, service and route state, and receipts before taking action.

| Failure | Expected safe state and operator action |
| --- | --- |
| Dirty/diverged checkout, missing CI/helper | Refused before server deployment. Fix checkout/CI or complete the separately reviewed helper installation. |
| Preflight/host backup-lock contention | Prior application retained; root receipt/lock retained if acquisition began. Wait for the existing backup job, inspect its result and prior application health, then archive the deployment lock before a new invocation. Never interrupt another application's backup. |
| Build or publication failure before migration | Prior release normally remains public/running. Check exact `current` target. If publication switched releases before failing, the helper withdraws/stops Muzeum; diagnose the candidate rather than automatically rolling back. |
| Withdrawal eligibility or withdrawal refusal | Previously published services remain running. Confirm the live route and schema before archiving the failed attempt. An uncertain result requires manual route inspection, with migration unattempted and service state preserved. |
| Backup or isolated recovery failure | No migration after a failed pre-backup gate. Muzeum remains withdrawn/stopped once migration preparation began; old data/releases remain. Diagnose repository, disk, credentials and protected receipts; independently verify recovery before resuming. A post-backup failure leaves the new schema/release stopped and preserves all live data. |
| Migration failure/timeout | Route withdrawn, writers stopped, lock retained. Inspect committed versions, active SQL/process groups, invalid concurrent indexes and protected diagnostics. Never assume transactional rollback or that nothing committed. Repair forward with a reviewed compatible candidate; index-only repair needs review. No `db:rollback`, source reset or automatic P1.1 fallback. |
| Source fingerprint/schema/grant failure | Keep route/writers off. Preserve evidence and backups, compare exact original columns/triggers, and review forward repair. Do not normalize the failed receipt or bypass the gate. |
| Restart/readiness/activation failure | Withdraw only Muzeum where possible and stop its services, retaining the published candidate and data. Inspect Muzeum journals, loopback/DB readiness, worker heartbeats and credentials; use a compatible forward fix. Once a migration may have run or a different release is published, a failed withdrawal still calls for stopping Muzeum and inspecting the route. Preserve audit evidence and shared configuration. |
| Cleanup failure | Deployment stays incomplete/locked; the failure hook stops the new candidate. Inspect the exact release/cache ownership; repair only disposable Muzeum cache permissions after review. Never recursively change protected shared configuration ownership. |
| Client crash/SSH loss | No automatic lease expiry or rollback. Verify whether the root phase is still executing; finish or safely withdraw only Muzeum under operator control, retain all data, and reconcile migration/recovery receipts before a new attempt. |

To retry, an authorized operator must first establish no phase/migration/backup process remains, reconcile `current`, schema versions, source integrity, public route and writer state, and preserve the token receipt. Under the root phase lock, **archive rather than delete** `active.json` with an operator recovery reference. No unlock task or timeout silently approves this decision. Restore a verified compatible Muzeum service state using the existing manual runbook helpers, or complete a separately reviewed forward repair; then rerun the clean synchronized command. Actual restoration over production still needs separate explicit downtime/data-loss approval and isolated replacement targets. Do not restore an older snapshot over live data.

## Installation review

Review the [shared Caddy activation and ownership contract](https://github.com/harvj/infrastructure) together with the Muzeum deployment files. Review `config/deploy.rb`, `lib/muzeum_deployment_revision.rb`, `ops/deploy/muzeum_deploy.py`, `ops/deploy/inspect.rb`, and `ops/provision/muzeum-migrate` together. Verify the existing production backup modules/services and restricted identities match assumptions. Rehearse on a disposable host if service/Caddy behavior has changed. Resolve legacy Bootsnap ownership only inside identified disposable release caches; preserve shared credentials, data and recovery material.

After the authorized focused safety review, install the coordinator and inspector as root-owned, non-writable files in `/usr/local/lib/muzeum-deploy/`, expose `/usr/local/sbin/muzeum-deploy` as a root-owned symlink to the coordinator, update the root-owned restricted migration helper, and grant the Muzeum deployment identity only `sudo -n /usr/local/sbin/muzeum-deploy *`. The coordinator validates phase/SHA/token/release boundaries and only controls Muzeum. Do not run application code as root. Its Rails inspector executes as `muzeum`; migrations execute as `muzeum-migrate`; fingerprints use `muzeum_backup`. Create no new credentials or scheduler. The version handshake covers both installed coordinator and inspector bytes; migrations additionally check the installed migrator against the reviewed candidate bytes. The command deliberately cannot self-install or update privileged helpers. The root `preflight` action holds the existing backup lock and invokes the installed backup API's freshness action directly; it never launches the CLI that would reacquire the same lock. `receipt SHA TOKEN` exposes only nonsecret outcome fields. `cancel SHA TOKEN` is restricted to unchanged preparation before any deployment/migration and retains the cancelled receipt while releasing the application lock.

## GitHub tracks deployments; local Capistrano performs them

View production history at [GitHub deployments](https://github.com/harvj/muzeum/deployments). The operator's existing authenticated `gh` CLI calls the [native Deployments API](https://docs.github.com/en/rest/deployments/deployments) and [deployment statuses API](https://docs.github.com/en/rest/deployments/statuses). No GitHub token, API client, or reporting credential is installed on production. CI remains push/pull-request verification only; no Actions deployment trigger is added.

Creation uses the full immutable SHA, `auto_merge: false`, `environment: production`, and an empty required-context list because the local command has already verified the latest exact-SHA CI result. Status descriptions contain only the short SHA and verification/outcome summary; the environment URL is `https://muzeum.fm`. Payload contains the nonsecret token and receipt basename, allowing correlation with `/var/lib/muzeum-deploy/<token>.json`. Backup references, recovery material, protected diagnostics and credentials stay out of GitHub.

The local outbox lives in `<git-common-dir>/muzeum-deployments/`, with mode-0600 per-token records and a local reporting lock. It is not tracked by Git and does not dirty the checkout. The server's persistent application lock serializes actual deployment attempts, including operators using different checkouts. API calls are bounded to 30 seconds. The actual server result is retained independently of reporting; post-success reporting failure never invokes rollback, service withdrawal or the failure hook. It prints an explicit pending-report warning. Resolve pending reports before a new deployment, so an old delayed success cannot overwrite a newer attempt's history.

Retry only publication, without rebuilding, migration, backup, restart or redeployment:

```sh
cap production 'muzeum:report[<32-character-receipt-token>]'
```

Retry reads the authenticated server receipt and derives status from it. Published/verified-but-not-complete phases remain non-success and incomplete attempts stay visibly pending. A lost status response is reconciled by reading the latest status before posting; matching states are not duplicated and contradictory terminal states (including externally retired/inactive deployments) are refused.

GitHub does not supply a create-idempotency key. Persist creation intent before POST and use a unique token in the deployment payload. After an ambiguous create response, retry **lookup only**: reuse the matching record, reject multiple matches, and never blindly create another record if lookup cannot yet confirm whether the first request was accepted. Such an uncertain attempt requires later lookup or explicit operator reconciliation; do not delete/reset the outbox or clear a server lock merely to bypass it. If an outage occurred before a create request was submitted, normal retry may safely create the cancelled attempt's record and publish `error`. This deliberate fail-closed case prevents duplicates without inventing an exactly-once API guarantee.

Optional non-deploying operator check:

```sh
cap production muzeum:preflight
```

It validates clean synchronized local main/CI, the version handshake and production readiness without creating a GitHub Deployment, acquiring a persistent deployment attempt, running migrations or publishing/restarting a release.

## Reviewed operator releases

The detached [operator Capistrano runner](../../ops/operator-runner/ops/capistrano) is the split-identity path used for the December 4, 2026 v0.11.0-rc.1 activation. Export `ops/operator-runner` from a reviewed Git revision to a separate directory on the authorized operator workstation. Run Capistrano from the exported runner’s `ops/capistrano` directory. The release checkout stays clean, synchronized, and separate. The workstation needs a local Capistrano bundle, the authenticated `gh` CLI, and both existing host-key-verified SSH profiles. The `muzeum` account stages the artifact and switches the Capistrano pointer. The `harvj` operator profile invokes the existing protected helper on the same host. Keep both identities and their credentials in the workstation’s normal SSH configuration.

The scratch runner originally lived at `/tmp/muzeum-v074-production/operator/ops/capistrano`. Its production configuration and staging task were recovered from the previous activation and operator sessions. The runner base is retained in [the v0.11.0-rc.1 verification revision](https://github.com/harvj/muzeum/tree/7c416dfd9fc628ef76d0332e2bf24a96ba20305a/ops/capistrano). The recovery and installed helper handshake are recorded in [Infrastructure #68](https://github.com/harvj/infrastructure/issues/68#issuecomment-7421888346).

1. Verify both SSH identities and their host keys. Parse the detached configuration with `bundle exec cap production -AT`. Through the operator profile, run `ssh -o BatchMode=yes -o StrictHostKeyChecking=yes harvj 'sudo -n /usr/local/sbin/muzeum-deploy version'`. Compare that result with the reviewed coordinator-plus-inspector digest for the exact release. Then run the existing protected read-only `preflight` phase through the same profile. Preserve a matching healthy baseline, current backup/recovery evidence, and the retained compatible rollback artifact.
2. Select the full release SHA and approved live baseline. Require a clean, synchronized release checkout, passing exact-SHA release-branch CI, and reachability through protected `main` before activation. Use `MUZEUM_CHECKOUT`, `MUZEUM_BRANCH`, `MUZEUM_REVISION`, and `MUZEUM_BASELINE` to identify those inputs. The detached runner uses the workstation bundle selected by `BUNDLE_GEMFILE`; the production configuration invokes the pinned server Ruby and frozen release bundle.
3. With the selected revision and baseline, run `bundle exec cap production muzeum:stage_for_identity` to get the staged directory and artifact identity. Independently verify that exact retained artifact, then complete the exact-SHA signed Shell review. Supply the verified directory timestamp as `MUZEUM_STAGED_RELEASE`, the full artifact identity file as `MUZEUM_QUALIFIED_ARTIFACT`, and the reviewed Shell verifier, review file, and selected/adopted versions through the existing Shell preflight inputs.
4. From the same detached directory run `bundle exec cap production deploy`. The protected `begin-operator` phase compares the live baseline under the phase lock. The runner checks the retained seal before activation and verifies the running artifact before completing and reporting the deployment. Run the candidate smoke against the live verified identity and retain the guarded receipt. Stable publication and footer reconciliation remain separate.

If the approved runner or workstation environment is unavailable, coordinate recovery with Infrastructure. Keep protected helper calls under the operator profile and retain the existing routine SSH privileges. The disposable configuration is for isolated verification.

## Reproduction and limits

Use a dedicated disposable PostgreSQL cluster and fixture credentials only:

```sh
MUZEUM_DEPLOY_TEST_PGPORT=<isolated-port> \
MUZEUM_DEPLOY_TEST_PGBIN=<postgres-bin-directory> \
MUZEUM_DEPLOY_TEST_RESTIC=<restic-binary> \
python3 -m unittest discover -s ops/deploy -p 'test_*.py' -v
bundle exec rspec spec/operations/deployment_revision_spec.rb
bundle exec cap production -T
```

Fixtures create only `muzeum_deploy_test_*` databases, synthetic observations/raw pages/OIDC principals/interpretation decisions, and production-named restricted roles in the **dedicated disposable cluster**. The inspector fixture refuses a cluster already containing those roles. Real PostgreSQL, Rails migrations, Restic encryption/read-data checks, four-database isolated restores and full application schema inspection run locally and in CI. Service restart, publication faults and Caddy boundaries use a disposable filesystem/service adapter, not production systemd/Caddy. These tests do not replace the required separate installation review or claim a second live production deployment. Never use a production port/URL. Retained verification results: [verification](verification.md).

### Explicit operator force for a sealed code-only release

The operator's explicit force instruction uses the same pinned Capistrano
workflow with `cap production muzeum:force_deploy`. Apply the reviewed
[operator runner patch](../../ops/deploy/operator-force-capistrano.patch)
to the existing detached operator configuration. Supply the already
qualified staged release and its exact artifact evidence as for a retained
release. The normal deployment task never selects this mode automatically.

The root coordinator may ignore the global backup lock only when it can
identify the running CE-only capture and verify its inherited lock descriptor
and disk headroom. The Muzeum phase lock, migration lock, Muzeum-only
backup/restore lock, protected main, artifact digest, database inspection,
backup receipts, and readiness remain required. Pointer publication runs
inside the same Muzeum guard as the final artifact and schema checks.
Migrations always use the normal workflow.

A failed pre-publication attempt can be archived under the phase lock only
after verifying the original serving revision, route, recovery evidence and
service health with no migration or withdrawal intent. The receipt records
operator identity, exact artifact, the archived record and any coordination
override. Attempts with ambiguous or post-publication state remain subject
to manual recovery.

The Muzeum backup and restore entry points must be installed together with
the coordinator and permanent root-owned `/var/lib/harvj-backups/muzeum/recovery.lock`.
Retain the shared scratch inode for ordinary backup and restore. During
installation, prove legacy callers are quiescent under their existing
shared lock or its continuously held CE capture and verify the exact
replacement bytes before enabling the operator command.
