# Public landing page

The shared shell, Site Art, appearance controls and footer frame a public introduction and three aggregate displays. The space beneath the introduction is reserved for future access controls. Published profile routes retain their separate authorized publication behavior.

## Aggregate definitions

- **Catalog resolution** counts distinct exact `(Last.fm account, reported artist, reported album, reported track)` tuples present in stored imported scrobbles. Exact text and SQL nulls follow the Resolution workspace and do not require a pre-existing ledger Surface row. Native listening observations are outside this source-specific denominator. A distinct tuple is resolved if at least one constituent observation has an effective Recording or Song attribution in at least one currently authorized listener archive. The calculation reuses the ledger's effective-head and archive-grant logic, including per-observation overrides and unresolved decisions. Disagreement between listener views does not create extra tuples. The page receives counts only. It exposes no source tuples, attribution decisions, account IDs or per-listener data.
- **Canonical knowledge** counts rows in the canonical Artist, Song, Recording and Release catalogs.
- **Musical character** counts each canonical Artist once by the first effective shared color, including the neutral bucket. Coverage is the number of Artists with any shared color divided by all canonical Artists. The identity-size totals use the same effective shared palettes. Personal palettes do not contribute. The visible legend describes musical character using the existing palette.

An existing Solid Queue scheduler refreshes the snapshot hourly. The publication job has a database statement timeout and writes atomically to shared application storage. The anonymous action reads only the current aggregate file. During initial capture or if the file is absent, the introduction remains available. Failed refreshes leave the previous verified projection readable.

The first successful refresh each UTC day records real canonical totals for that day. A growth chart is deferred until the series is long enough to present meaningful observations. Historical days are never backfilled from entity creation dates.

## Activation

After activating the qualified application, use the runtime environment to seed the first production projection with `bin/rails runner 'PublicCatalogSnapshot.refresh!'`. Verify the resulting public counts against the saved projection and leave subsequent hourly refreshes to the existing worker. The storage projection is independent of application deployment and requires no schema change.
