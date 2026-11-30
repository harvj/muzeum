# Contextual recording titles

Observation 293215 reports “Blood In Your Eyes (from GTAVI: The Album)” for both recording and album. Assessment 490 retained an artist-ID-scoped literal search with zero usable recordings, a name-scoped literal search returning HTTP 503, and a cached literal release search. Assessment 458 shows an earlier attempt reached the short-title variant but that request also returned HTTP 503. The observed title and album have no MusicBrainz IDs of their own.

A direct artist-ID-scoped query for “Blood In Your Eyes” subsequently returned one result (HTTP 200), recording `44852825-b0b8-4587-8292-ac226056afb4`. Its MusicBrainz recording document credits Tove Lo and lists official singles and albums with the Soundtrack secondary type. Existing canonical collection policy excludes that type, so this change supports discovery of the recording for review while preserving the requirement for a qualifying release.

The workspace recognizes a final parenthesized or bracketed “from …” as search context. It tries the short title first using the existing artist scope, then the literal title if the provider is available and no short-title result has matching title and primary credit. Both searches use the existing cache, provider pacing, and request budget. A scoped result carrying a different primary artist ID is rejected even if the displayed name is the same. The observed strings and claims are retained verbatim. A search result supplies a candidate and evidence for publication research. Canonical admission still requires independently verified recording and release evidence.

## Qualification

The approved designation is v0.9.1-rc.1. Published v0.9.0 is the production baseline and rollback.

- [Protected PR](https://github.com/harvj/muzeum/pull/77)
- [Exact release CI](https://github.com/harvj/muzeum/actions/runs/46337460406)
- [Disposable staging and rollback](https://github.com/harvj/muzeum/actions/runs/46337462336)
- [Standard authenticated Chromium](chromium/native-auth.json)
- [Desktop and mobile contextual title probe](chromium/contextual-title.json)

The focused Chromium probe used the retained title and a public MusicBrainz recording response. A separate disposable assessment replayed a 503. Both were review-only. The focused probe intercepted provider responses, and the standard browser suite independently checked Auth and the existing catalog workflows.

Production rc.1 is active. Observation 293215 was inspected read-only. A fresh production refresh remains for owner review.
