abort "Disposable database required" unless ENV.fetch("DATABASE_URL").end_with?("/muzeum_fixture_primary")
ledger = RecordingResolution::Ledger
mode = ARGV.fetch(0)
if mode == "seed"
  listener = User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "song-rollback-fixture", lastfm_username: "song-rollback-fixture")
  song = Song.create!(title: "Northbound", artist_credit: "Signal Fires")
  recording = Recording.create!(title: song.title, mbid: SecureRandom.uuid)
  alternate = Recording.create!(title: song.title, mbid: SecureRandom.uuid)
  [ recording, alternate ].each do |version|
    SongRecordingDecision.record!(listener:, recording: version, song:, expected_head: nil, reason: "Fixture live programs")
  end
  play = listener.scrobbles.create!(played_at: Time.current, payload: { "artist_name" => song.artist_credit, "track_name" => song.title })
  other = listener.scrobbles.create!(played_at: play.played_at - 1.day, payload: play.payload)
  base = ledger.record!(listener:, scrobble: play, scope: :surface, mode: "resolved", reason: "Fixture", recording:)
  decision = ledger.record!(listener:, scrobble: play, scope: :scrobble, mode: "song_only", reason: "Fixture song only", song:)
  File.write("/tmp/muzeum-song-094-ids.txt", [ listener.id, song.id, play.id, other.id, base.id, decision.id, alternate.id ].join(","))
else
  user, song_id, play, other, base, decision, alternate = File.read("/tmp/muzeum-song-094-ids.txt").split(",").map(&:to_i)
  listener = User.find(user)
  effective = ledger.effective(listener).find(play)
  abort "The original individual head must win" unless effective.effective_recording_decision_id == decision && effective.effective_recording_id.nil?
  if mode == "legacy"
    abort "Old code should treat the preserved individual override as unresolved" unless effective.effective_recording_mode == "unresolved"
    ledger.record!(listener:, scrobble: Scrobble.find(play), scope: :surface, mode: "resolved", reason: "Legacy operation",
      recording: Recording.find(alternate), expected_head: base)
    abort "Legacy writer overwrote explicit play override" unless ledger.effective(listener).find(play).effective_recording_decision_id == decision
    puts "Published v0.9.3 read and wrote the migrated database while preserving the explicit individual override."
  else
    abort "Song attribution or count lost" unless effective.explicit_song_id == song_id && ledger.for_song(listener, Song.find(song_id)).count(:id) == 2
    abort "Legacy operation did not persist for sibling play" unless ledger.effective(listener).find(other).effective_recording_id == alternate
    puts "v0.9.4 reentry restored the song-only projection and reconciled both plays."
  end
end
