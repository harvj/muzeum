# Muzeum v0.9.5 stable publication

The owner-approved rc.4 was promoted in place. The public footer displays Muzeum v0.9.5. The exact release, artifact seal and native deployment 8210523793 agree.

- Production and stable tag commit `eb05838d030b8530183445528fd4e19bf1196706`
- Production artifact SHA-256 `da48eef5862d6efd432446af16e1483a7ac390c81da828bc35a2039e1ebce1aa`
- Protected main `50336f8cc91d921e27b020efa5576ce25d9a0720` contains the tagged commit
- Verified rollback reader `5f22f42af586ae8b2966d1d9afdebd42ed49c192`, SHA-256 `fab42001e0503aeaf334a6be31f3fd1920045e696f1c6c0f68ff596ee3f26418`

[GitHub release and changelog](https://github.com/harvj/muzeum/releases/tag/v0.9.5) · [rc.4 qualification](rc4/production.md) · [Production deployments](https://github.com/harvj/muzeum/deployments)

The stable tag and uploaded candidate identity were verified against the running seal. The promotion updated the publication receipt without rebuilding or redeploying. The release path and process identities for Muzeum web and worker, Auth, Continuum Engine, Caddy, and both Remote Gaming services matched across publication. Production /up returned HTTP 200. Auth discovery, private-route protection and Solid Queue health passed.

Database fingerprints for the checked observations, listening decisions, version descriptions, reconciliation history, memberships and preferences matched. The existing Dangerous Drug reconciliation produced one eligible play and 402,946 ms for the effective Recording, on each verified release, and across the combined membership. The Song count was one. The scope of these figures is the reconciled Recording's contribution to the releases.

Read-only archive service medians across five warm samples before promotion were 12.5 ms for Latest All and 52.7 ms for Latest Unresolved. The first stable sample was 17.6 and 75.7 ms. A repeat measured 15.4 and 73.1 ms. These samples varied within the range observed on the same rc.4 artifact during qualification. The archive code, artifact and running processes stayed the same.
