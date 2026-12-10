# Automatic Musical Identity

Shared Artist colors can be derived from MusicBrainz. They use the same Guide controls, catalog presentation, inheritance, and listening charts as other shared colors. A curator can replace shared colors or leave an Artist neutral. Listeners can override shared colors for their own library. The system retains MusicBrainz metadata, rule version, weighted scores, and the selection reason in append-only catalog evidence.

## Guide and rule version

The primary color describes the dominant musical identity. The optional secondary describes another defining affinity. An entity can have up to two ordered colors. The Guide and palette keep their existing color values. Salmon emphasizes power pop, indie rock, and emo. Brown emphasizes alternative rock and grunge alongside classic and hard rock. Genre mappings reflect each style's characteristics. Post-punk combines rock structure with new-wave rhythm and production. Post-punk revival can also support salmon where independent guitar-band songwriting is characteristic. Folk rock leads with folk songwriting, and generic rock supplies insufficient affinity by itself.

The [version 2 mapping](../../config/musical_identity/genres-v2.tsv) covers the same 2,230 MusicBrainz genre names and reviewed additional terms as [version 1](../../config/musical_identity/genres-v1.tsv). It matches normalized whole terms. When identical labels occur in genres and tags, use the genre count. Take the strongest positive weighted contribution to each color, so related labels do not multiply evidence. Order by score and use Guide order for a tied pair.

A leading score below 6 is insufficient. A secondary must score at least half the primary and stand apart from the next score. If the third score reaches three quarters of the second, keep only the primary when the second scores below three quarters of the first. If all three are close by those criteria, the evidence is ambiguous. Weaker influences do not prevent a well-supported pair. All scores remain available internally.

## Precedence and reconciliation

A listener's direct palette comes first. A deliberate shared Artist decision, including an empty decision to leave the Artist neutral, takes precedence over automatic shared colors. Earlier rejections retain that same authority. When a Release or Recording has no direct palette, it inherits through existing Artist credit relationships when effective palettes agree. Colors affect the presentation of listening charts and ranks. Play counts and time accounting are unchanged.

The production audit at the rc.1 baseline found zero historical or current three-color decisions, in both the shared and personal streams, and zero stored automatic revisions. Existing decisions remain immutable. If an older database contains a three-color decision, display its first two in their original order and show all three in the Guide to the affected listener or authorized curator. The listener or curator can save a replacement through the ordinary editor, which appends a decision and preserves the old palette, rationale, author and date. Inherited colors use the displayed pair without rewriting the Artist or its descendants.

## Retained comparison

The 29 Artists below use [the retained review evidence](artist-review-evidence.json), with no new provider requests. The table compares interpretations even when an existing deliberate palette takes precedence.

| Artist | Existing deliberate palette | rc.1 proposal | rc.2 interpretation | rc.2 scores |
| --- | --- | --- | --- | --- |
| A Place to Bury Strangers | brown | green → salmon → gray | Neutral | green 32, brown 28, salmon 28, yellow 14, gray 14 (ambiguous) |
| Arca | None | green | green | green 32, yellow 8, pink 4, purple 4, gray 4 (assigned) |
| A Tribe Called Quest | purple | purple | purple | purple 68, light-green 18, blue 4 (assigned) |
| Black Sabbath | black | black → brown | black → brown | black 216, brown 108, blue 2 (assigned) |
| Bloc Party | salmon → brown | salmon → brown | salmon → brown | salmon 48, brown 28, gray 8, green 2 (assigned) |
| Blur | brown | salmon → brown | brown → salmon | brown 76, salmon 72, green 8, gray 8, pink 4, yellow 4 (assigned) |
| Boards of Canada | yellow → gray | yellow → gray | yellow → gray | yellow 100, gray 50, beige 24, green 4 (assigned) |
| Burna Boy | None | Neutral | Neutral | pink 4 (insufficient) |
| Chappell Roan | pink | pink → gray | pink → gray | pink 28, gray 20, salmon 6, beige 4, brown 2 (assigned) |
| Charli xcx | pink → gray | pink → gray | pink → gray | pink 72, gray 40, salmon 4, blue 4, purple 4, green 2 (assigned) |
| Clairo | None | pink → salmon | pink | pink 16, salmon 6, beige 4, yellow 2 (assigned) |
| Dead Can Dance | green → gray | gray → salmon | gray | gray 56, green 24, yellow 20, brown 4 (assigned) |
| Fuerza Regida | None | Neutral | Neutral | No mapped support (insufficient) |
| Helado Negro | None | Neutral | Neutral | salmon 4, orange 4, gray 4 (insufficient) |
| Interpol | brown | salmon → gray → brown | salmon → brown | salmon 32, brown 24, gray 12, yellow 2, green 2 (assigned) |
| Laurel Halo | yellow | Neutral | yellow → gray | yellow 12, gray 12, pink 8, green 8 (assigned) |
| McCoy Tyner | light-green | light-green | light-green | light-green 12 (assigned) |
| Miguel | blue | blue | blue | blue 12, pink 4, purple 4 (assigned) |
| Nine Inch Nails | brown → black | brown → gray | brown → gray | brown 160, gray 120, black 32, yellow 4, green 2 (assigned) |
| Queendom Come | None | Neutral | Neutral | No mapped support (insufficient) |
| Radiohead | brown | salmon → brown | brown | brown 172, green 60, salmon 20, pink 12, gray 8, yellow 4 (assigned) |
| Robert Glasper | None | light-green → blue | light-green → blue | light-green 12, blue 8, pink 4, purple 4 (assigned) |
| Songs: Ohia | beige | brown → salmon → beige | beige | beige 12, brown 8, salmon 8 (assigned) |
| The 1975 | light-green | salmon → pink → brown | salmon → pink | salmon 32, pink 24, brown 12, gray 12, yellow 8, green 8 (assigned) |
| Various Artists | None | Neutral | Neutral | No mapped support (insufficient) |
| Wednesday | None | Neutral | salmon → beige | salmon 16, beige 16, yellow 8, pink 4 (assigned) |
| Yaeji | None | Neutral | Neutral | yellow 4, purple 4, gray 4 (insufficient) |
| Yussef Dayes | None | light-green | light-green | light-green 8 (assigned) |
| 坂本慎太郎 | blue → brown | Neutral | Neutral | brown 4, salmon 4 (insufficient) |

- **Radiohead** moves to brown alone. Alternative rock has substantially stronger support than the smaller experimental and indie affinities.
- **Blur** moves brown first on alternative-rock votes. Britpop and indie-rock evidence independently support salmon.
- **Bloc Party** retains salmon followed by brown. Indie rock leads, and alternative rock and post-punk revival support brown.
- **Interpol** retains salmon as primary and brown as secondary. Its new-wave affinity trails both guitar styles.
- **A Place to Bury Strangers** abstains. Noise rock, post-punk, and shoegaze leave experimental, brown and salmon scores too close to establish a defining pair. The deliberate brown assignment stays in force.
- **Songs: Ohia** moves to beige alone. Folk songwriting leads, while secondary rock and indie scores are too close to distinguish.
- **The 1975** is interpreted as salmon and pink on indie rock and pop-song evidence. The existing deliberate Jazz assignment takes precedence.
- **Wednesday** moves from neutral to salmon and beige. Indie rock and alternative country each score 16. Shoegaze texture at 8 does not displace either defining affinity.

## Acquisition and review

Use the existing catalog worker and provider request budget. `bin/rails musical_identity:enrich_artists` accepts the bounded `AFTER_ID` and `LIMIT` parameters. `RETAINED_ONLY=1` reinterprets stored metadata without a provider request. `REFRESH=1` opts into the existing cached lookup. Leave `MUZEUM_AUTOMATIC_ARTIST_COLORS` unset during candidate review, and keep broad batch enrichment off until acceptance. When enabled, newly established MusicBrainz Artist associations use the same background worker. There are no page-render provider calls.

[Guide screenshots](../design/verification/v0.11.1-rc.2/README.md) show the ordinary shared editor.
