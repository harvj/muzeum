# Muzeum v0.9.4-rc.1 qualification

Candidate commit `a6923885639cf26d3ba79631f20f4d73cf036f63`. Published v0.9.3 supplied the visual baseline and the compatibility target.

- [Exact commit CI](https://github.com/harvj/muzeum/actions/runs/46537178468), [protected PR CI](https://github.com/harvj/muzeum/actions/runs/46537187415), and [disposable deployment and recovery](https://github.com/harvj/muzeum/actions/runs/46537222167).
- [Desktop light](compare-desktop-light.png), [desktop dark](compare-desktop-dark.png), [mobile light](compare-mobile-light.png), and [mobile dark](compare-mobile-dark.png). Each existing workflow shows published v0.9.3 above the candidate. The new Play and Song pages appear in the candidate row only. The masks hide account labels. Crash admission, Interpol recording alternatives, and the existing canonical workflow are pixel-identical across the matrix. Other comparisons include differing assessment times or footer versions.
- [Chromium matrix](chromium-matrix.json) and [native Auth steps](native-auth-results.json). The fixture includes a studio version and distinct live versions with date and venue evidence. The native Auth checks exercise consecutive confirmations from Plays.
- [Archive-scale timings](archive-performance.txt) use 300,000 generated plays. The warm Recent query was 0.68 ms at baseline and 0.70 ms with the candidate. The filtered unresolved substring query was 1,462.23 ms and 1,462.71 ms. A warm song-history count took 1.06 ms.
- The request regression verifies an explicit individual Song decision blocks recording inheritance, survives a subsequent surface decision, and can be reverted. During reassignment, the song total stays constant while recording credit moves. The published v0.9.3 application preserved the individual decision during the post-write rollback rehearsal. The candidate restored the Song projection on reentry.
- The [Vampire publication evidence](../vampire-evidence.md) distinguishes directly verified source data from the controlled replay. MusicBrainz returned HTTP 503 for the detailed album release-group lookup. The replay supplied that group date under controlled conditions. The May publication's mix remains open.

Protected CI passed 466 Rails examples on the exact commit. [Signed Shell preflight](signed-preflight.txt) and [Shell result](shell-result.json) cover the same revision. The [disposable recovery receipt](disposable-recovery.txt) records verified restoration of all four databases before and after migration and a successful switch to the v0.9.3 application after Song decisions were written.

[Production activation receipt](production-activation.md) documents the infrastructure blocker and continued v0.9.3 availability. The candidate is staged for a guarded retry.

[Completed production activation](production-resume.md) supersedes the earlier stopped attempt and records the fresh production backup and restoration receipts.
