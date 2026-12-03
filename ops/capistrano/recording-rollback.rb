abort "Disposable database required" unless ENV.fetch("DATABASE_URL").include?("/muzeum_fixture_") ||
  ENV.fetch("DATABASE_URL").include?("/muzeum_recovery_")

if ARGV.fetch(0) == "seed"
  listener = User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "populated-recording-recovery", lastfm_username: "populated-recording-recovery")
  LastfmAccount.associate!(listener, "populated-recording-recovery")
  song = Song.create!(title: "Dangerous Drug", artist_credit: "Desire")
  recordings = [ 402_000, 400_000 ].map.with_index do |duration, index|
    recording = Recording.create!(title: song.title, mbid: SecureRandom.uuid, duration_ms: duration)
    release = Release.create!(title: "Verified fixture #{index}", catalog_verified_at: Time.current)
    release.catalog_track_slots.create!(recording:, title: recording.title, position: 1, medium: 1,
      duration_ms: duration, track_mbid: SecureRandom.uuid, source_recording_mbid: recording.mbid)
    SongRecordingDecision.record!(listener:, recording:, song:, expected_head: nil, reason: "Disposable verified Song")
    play = listener.scrobbles.create!(lastfm_account: listener.source_account, played_at: Time.current - index.days,
      payload: { "track_name" => recording.title, "artist_name" => song.artist_credit, "album_name" => release.title })
    RecordingResolution::Ledger.record!(listener:, scrobble: play, scope: :scrobble, mode: "resolved",
      recording:, reason: "Retain the historical recording target")
    recording
  end
  first, other = recordings
  review = RecordingReconciliation.preview(recordings)
  RecordingReconciliation.reconcile!(user: listener, recordings:, survivor_id: first.id, duration_source_id: other.id,
    reason: "Disposable listening comparison", expected: review.fetch(:token))
  head = RecordingDescriptionDecision.record!(user: listener, recording: first, expected: nil, description: "First description")
  RecordingDescriptionDecision.record!(user: listener, recording: first, expected: head.id, description: "Reviewed description")
  MusicbrainzContributionDraft.create!(user: listener, scrobble: listener.scrobbles.first!,
    fields: { "title" => "Example recovery session", "artist" => "Disposable example", "tracklist" => "A track" })
else
  draft = ApplicationRecord.connection.select_value("SELECT fields->>'title' FROM musicbrainz_contribution_drafts")
  abort "Changed contribution history" unless draft == "Example recovery session"
  abort "Reconciliation writes still enabled" if RecordingReconciliation.writes_enabled?
  listener = User.find_by!(lastfm_username: "populated-recording-recovery")
  song = Song.find_by!(title: "Dangerous Drug")
  first, other = Recording.order(:id).to_a
  ledger = RecordingResolution::Ledger
  event = RecordingReconciliation.sole
  abort "Changed reconciliation history" unless event.user_id == listener.id && event.after_memberships.size == 2
  abort "Changed description history" unless RecordingDescriptionDecision.count == 2 && first.version_description == "Reviewed description"
  abort "Split provider identity" unless RecordingSourceDecision.resolve(other.mbid) == first && RecordingSourceDecision.resolve_source(other.mbid) == other
  total = CatalogListening.new(ledger.for_recordings(listener, first.id)).total
  abort "Changed recording totals" unless total.plays == 2 && total.milliseconds == 800_000
  abort "Changed Song totals" unless ledger.for_song(listener, song).count(:id) == 2
  memberships = ReleaseConfigurationSelection.new(listener, Release.order(:id).ids).memberships
  abort "Changed memberships" unless memberships.size == 2 && memberships.map(&:last).uniq == [first.id]
  abort "Changed release totals" unless memberships.map { |_, id| ledger.for_recordings(listener, id).count(:id) } == [2, 2]
  abort "Duplicate union" unless ledger.for_recordings(listener, memberships.map(&:last)).count(:id) == 2
  abort "Changed decision targets" unless RecordingResolution::Decision.order(:id).pluck(:recording_id) == [first.id, other.id]
  abort "Changed source slots" unless CatalogTrackSlot.order(:id).pluck(:recording_id, :duration_ms) == [[first.id, 402_000], [other.id, 400_000]]
  puts "Writer disabled; Recording 2 plays / 800000 ms; Song 2; both releases 2 each; union 2; source slots and historical decision targets intact."
end
