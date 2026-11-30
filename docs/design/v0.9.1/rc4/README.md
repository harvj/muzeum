# Release evidence recovery

Production assessment 494 (2026-11-30 03:27:42 UTC) reused four MusicBrainz results: recording lookup, recording-release browse, and the single and soundtrack group browses. It made two direct requests. The original `ac8f8f9f-1987-4f07-ae47-0d955422afb2` single returned 503. The `0a096f71-93fb-4f43-98ca-1030c9118ba7` soundtrack returned HTTP 200 but failed complete-tracklist validation. Neither group advanced to another candidate. Assessment 493 had two successful live group browses, two direct release 503s for the same editions, and two cache reuses. Neither assessment retained a verified tracklist.

The original-edition loop now records the exact failed edition and proceeds through the bounded alternatives while the provider permits it. It checks the recording's explicitly linked editions ahead of unlinked group entries and defers previously failed editions behind other candidates. Retained checked tracklists come first. The release group date identifies candidates, and complete edition verification and exact membership still control proposals.

The replay verifies the other November 10 single (`c897b421-4045-4329-84a3-661a8ceb5eff`) and the November 20 soundtrack (`b54d1eba-5acd-46d2-9ddf-0895fa2f26fe`). Both contain recording `44852825-b0b8-4587-8292-ac226056afb4`. The soundtrack match is track 22 after flattening 34 tracks across two media. The cold replay makes four edition lookups to recover two complete tracklists. The next attempt does not repeat either successful edition lookup. Shared cooldown and request caps continue to apply. Failed original editions do not repeat in the supplementary phase of the same run.

- [MusicBrainz recording relationships](https://musicbrainz.org/recording/44852825-b0b8-4587-8292-ac226056afb4)
- [Verified same-day single edition](https://musicbrainz.org/release/c897b421-4045-4329-84a3-661a8ceb5eff)
- [Verified soundtrack edition](https://musicbrainz.org/release/b54d1eba-5acd-46d2-9ddf-0895fa2f26fe)

The investigation journal confirms production run 385 ended incomplete with two provider requests charged against its budget and zero automatic retries. Run 384 also ended incomplete with four charged requests and zero automatic retries. The two direct edition requests ended their group loops before the alternate editions were considered. There was no checked original proposal for a supplementary error to overwrite.

## Qualification

- [Exact release-branch CI](https://github.com/harvj/muzeum/actions/runs/46347866577)
- [Protected integration](https://github.com/harvj/muzeum/pull/80)
- [Disposable deployment and rollback rehearsal](https://github.com/harvj/muzeum/actions/runs/46347897778)
- Shared Chromium used the disposable recording-origin replay, including the original single's HTTP 503 and the incomplete soundtrack listing. The checks exercise the complete recovered source programs and explicit admission with native Auth.
