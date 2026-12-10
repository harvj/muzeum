# Guide & Musical Identity

The public Guide presents Muzeum as a digital music shelf for exploring listening and deciding what to hear today. [The concept registry](../../config/guide.yml) supplies both the dedicated Guide and contextual excerpts. Stable slugs support direct links. Search and category filtering operate on that bounded registry. Contextual content loads on demand from the same application and returns focus to the originating link when closed. The registry, link, and contextual dialog arrangement follows the reviewed [Continuum Engine Vocabulary](https://github.com/harvj/self-funding-engine/blob/57f5e44919b86696b3780eaebeecf09a12f074f8/docs/ce-vocabulary.md). Muzeum owns its content and implementation.

The dedicated identity editor reads the shared default without applying any listener overrides. It separately explains the listener's effective palette and provides ordered personal choices. Catalog curators have a separate authenticated shared-maintenance page. Existing verification requirements for editing established identities still apply.

A deliberate neutral decision appends a personal decision with an empty palette and the neutral flag. Reset appends an empty palette without the flag. Historical empty decisions retain their reset semantics. The same effective decision lookup serves the catalog and the personal projection. Existing palettes, automatic interpretation and historical decisions are preserved.

The schema change adds one nullable flag without backfill. The older stable application can use the additive schema. During an application rollback, it displays defaults for newly recorded neutral decisions, while preserving those decisions for the corrected application. Keep the migration and decision history in place.

## Review refinements

Guide references now link selected existing headings and labels in the public overview, personal dashboard, release programs, listening history, and editors. The search fields request that browsers disable form-history suggestions. The listening dialog focuses its heading when it opens an empty search instead of focusing that field. Browser-controlled saved entries can still appear after a listener explicitly focuses the field. Authentication autofill is unaffected. Catalog search continues to return Muzeum's own matches after submission.
