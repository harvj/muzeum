# Recording origins across release types

The release eligibility check used to require an unclassified Album, Single or EP. The only exception was a Compilation Album with a unique earliest release group and no conventional candidates. Explicit Resolution review now applies the same official status, edition identity and complete tracklist checks across classifications. Release classifications remain in MusicBrainz provenance. The legacy unattended importer retains its existing authority.

Publication precedence is calculated using checked editions containing the exact recording MBID. Year-only and month-only dates are treated as ranges. Overlapping credible origins and incomplete earlier evidence are reported as uncertain. The release-group date selects editions to inspect for the collection's original program. It cannot date a recording absent from that program. A verified later collection remains distinguishable and can be selected explicitly where supported. No historical release is replaced on refresh.

The *Blood in Your Eyes* single (MusicBrainz release `ac8f8f9f-1987-4f07-ae47-0d955422afb2`) is dated November 10, 2026. The verified Various Artists *Grand Theft Auto VI: The Album* edition (`b54d1eba-5acd-46d2-9ddf-0895fa2f26fe`) is dated November 20. Both contain recording `44852825-b0b8-4587-8292-ac226056afb4`. The soundtrack track is disc 2, position 4, or track 22 in Muzeum's 34-track sequence. The inspected sources support the single as the earlier publication. Rockstar announced availability of the complete album on November 20. Its earlier launch announcement referred to November 19, which still follows the single. An undated deluxe edition cannot establish earlier precedence.

- [Official Apple Music single](https://music.apple.com/us/album/blood-in-your-eyes-from-gtavi-the-album-single/6831700338)
- [Rockstar album availability notice](https://www.rockstargames.com/newswire/article/k4a8955a93o747/grand-theft-auto-vi-the-album-now-available)
- [MusicBrainz recording and release relationships](https://musicbrainz.org/recording/44852825-b0b8-4587-8292-ac226056afb4)
- [MusicBrainz authoritative soundtrack edition](https://musicbrainz.org/release/b54d1eba-5acd-46d2-9ddf-0895fa2f26fe)

## Qualification

- [Exact release-branch CI](https://github.com/harvj/muzeum/actions/runs/46345368613)
- [Protected integration](https://github.com/harvj/muzeum/pull/79)
- [Disposable deployment and v0.9.0 rollback rehearsal](https://github.com/harvj/muzeum/actions/runs/46345396130)
- Shared Chromium used disposable native Auth. The recording-origin browser scenario exercised both verified publication choices and explicitly admitted the soundtrack in the disposable catalog.
