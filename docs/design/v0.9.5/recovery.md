# Recording reconciliation recovery gate

The reconciliation and version-description journals are append-only. The effective membership table is a keyed projection. Each active set is flat and has one survivor. Reconciliation replaces only the projection inside the journal transaction. Reversal restores the preceding map and appends a reversal event. Old Recording, source alias, track slot and resolution-decision rows remain addressable and recovery keeps the new tables.

The reconciliation write gate defaults off outside tests. Installing a schema and reader does not authorize opening that gate. Published v0.9.4 can run when the new projection is empty. With recorded reconciliations, it would render split statistics even though the source records are sound.

Before first production reconciliation, retain a compatible sealed reader as the rollback floor. In recovery, freeze reconciliation writes, retain all journals and boot an artifact with the projection reader. A return to v0.9.4 after first use requires a separately reviewed procedure. A physical schema rollback or production restore over current data is outside this procedure.

Qualify fresh encrypted backups and isolated restores of all four production-like databases with populated reconciliation and description journals. Exercise the fallback reader with writes denied, compare its recording, release and Song projections and preserved decision targets, then reenter the candidate and reproduce the same totals. Keep release membership preferences and neighboring services outside the recovery action.
