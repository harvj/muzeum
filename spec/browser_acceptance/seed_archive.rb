require "json"
require ENV.fetch("MUZEUM_BROWSER_FIXTURE")

abort "Disposable archive database required" unless ENV.fetch("DATABASE_URL").end_with?("/muzeum_browser_acceptance")
fixture = Object.new.extend(PublicProfileFixture).listening_profile_fixture
subject = JSON.parse(File.read(File.join(ENV.fetch("MUZEUM_BROWSER_WORK"), "identity.json"))).fetch("subject").to_s
fixture.fetch(:owner).update!(oidc_subject: subject)
abort "Unexpected fixture publication" if ListeningProfile.published.exists?(id: fixture.fetch(:profile).id)

require Rails.root.join("spec/support/birthday_production_fixture")
owner = fixture.fetch(:owner)
_, evidence = Object.new.extend(BirthdayProductionFixture).seed_birthday_review(owner)
credits = JSON.parse(Rails.root.join("spec/fixtures/musicbrainz/discovery/blur-checked-editions.json").read).first.fetch("artist-credit")

# Use a separate, title-only observation to exercise ambiguity without
# resolving one of the exact source recording IDs by default.
ambiguous_candidates = %w[
  f2903d45-03c8-4631-a1e1-3d0d33c57cbe
  6eb416f2-5649-497a-b36e-2e47c92f366b
  35b0f752-a764-46dd-a596-a9fb84b1ac96
]
recordings = JSON.parse(Rails.root.join("docs/design/unified-resolution/musicbrainz-recordings.json").read)
candidates = recordings.select { |recording| ambiguous_candidates.include?(recording.fetch("id")) }
  .map { |recording| recording.slice("id", "title", "length", "disambiguation").merge("artist-credit" => credits) }
ambiguous = Scrobble.create!(id: 293200, user: owner, lastfm_account: owner.source_account, played_at: Time.utc(2026, 11, 25),
  payload: { "artist_name" => "Blur", "track_name" => "There's No Other Way", "album_name" => "Leisure" })
ambiguous_surface = RecordingResolution::Ledger.attach!(ambiguous)
ambiguous_claims = ambiguous.payload.slice(*RecordingResolution::PilotRunner::CLAIM_FIELDS)
ambiguous_group = RecordingResolution::Group.create!(surface_id: ambiguous_surface.id, version: RecordingResolution::Ledger::VERSION,
  claims: ambiguous_claims)
ambiguity = evidence.slice("construction_editions", "review_tracklists", "reviewed_adjacent_programs", "reassessment")
  .merge("candidates" => candidates, "source_claims" => ambiguous_claims)
RecordingResolution::Assessment.create!(group_id: ambiguous_group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
  digest: Digest::SHA256.hexdigest(ambiguity.to_json), actor: "fixture", evidence: ambiguity)


require Rails.root.join("spec/support/discovery_replay")
require Rails.root.join("spec/support/release_membership_fixture")
membership_fixture = Object.new.extend(ReleaseMembershipFixture)
ReleaseMembershipFixture::CASES.each do |entry|
  plays, previous, _edition, studio, provider = membership_fixture.seed_release_membership_case(owner, entry)
  request = RecordingResolution::Investigation.new(owner, plays.first).request(refresh: true, reassessment: previous)
  CanonicalCatalog::Processor.new(request, session_factory: ->(*) { provider }).call
  latest = RecordingResolution::Assessment.where(group_id: previous.group_id).order(:id).last!
  abort "Expected verified release proposal" if CanonicalCatalog::ReviewedConstruction.for(latest, studio.fetch("id")).empty?
end

require Rails.root.join("spec/support/additional_recording_fixture")
release, edition, = Object.new.extend(AdditionalRecordingFixture).seed_additional_recording_release
snapshot = ReleaseConfiguration.retain!(release, edition, provenance: {})
ReleaseConfigurationDecision.select!(owner, release, snapshot)

midwest_editions = JSON.parse(Rails.root.join("spec/fixtures/musicbrainz/construction/midwest_princess_configurations.json").read)
midwest_album = midwest_editions.first
midwest_recording = midwest_album.fetch("media").first.fetch("tracks").fetch(6).fetch("recording")
65.times do |index|
  id = index.zero? ? 293212 : 294000 + index
  play = Scrobble.create!(id:, user: owner, lastfm_account: owner.source_account,
    played_at: Time.utc(2026, 11, 25) - index.hours,
    payload: { "artist_name" => "Chappell Roan", "track_name" => "HOT TO GO!", "album_name" => midwest_album.fetch("title") })
  surface = RecordingResolution::Ledger.attach!(play)
  next unless index.zero?
  claims = play.payload.slice(*RecordingResolution::PilotRunner::CLAIM_FIELDS)
  group = RecordingResolution::Group.create!(surface_id: surface.id, version: RecordingResolution::Ledger::VERSION, claims:)
  evidence = { "candidates" => [ midwest_recording ], "construction_editions" => midwest_editions, "source_claims" => claims,
    "recording_publications" => { midwest_recording.fetch("id") => { "original_groups" => [ midwest_album.dig("release-group", "id") ] } } }
  RecordingResolution::Assessment.create!(group_id: group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
    digest: Digest::SHA256.hexdigest(evidence.to_json), actor: "fixture", evidence:)
end

tithe_editions = JSON.parse(Rails.root.join("spec/fixtures/release_provenance/there-are-rules.json").read)
original = tithe_editions.find { |edition| edition.fetch("id").start_with?("a6d2beb7") }
tithe_recording = original.dig("media", 0, "tracks", 0, "recording")
tithe = Scrobble.create!(id: 293231, user: owner, lastfm_account: owner.source_account, played_at: Time.utc(2026, 11, 25),
  payload: { "artist_name" => "The Get Up Kids", "track_name" => "Tithe", "album_name" => "There Are Rules" })
21.times do |index|
  Scrobble.create!(id: 295000 + index, user: owner, lastfm_account: owner.source_account,
    played_at: tithe.played_at - (index + 1).hours, payload: tithe.payload)
end
expanded = tithe_editions.find { |edition| edition.fetch("id").start_with?("2cb27d8e") }
expanded.fetch("media").flat_map { |medium| medium.fetch("tracks") }.last(2).zip([ 30, 11 ]).each_with_index do |(track, count), group|
  recording = CanonicalCatalog::Store.recording!(track.fetch("recording"))
  count.times do |index|
    play = Scrobble.create!(id: 295100 + 50 * group + index, user: owner, lastfm_account: owner.source_account,
      played_at: tithe.played_at - (index + 30).hours,
      payload: tithe.payload.merge("track_name" => track.fetch("title")))
    next unless index.zero?

    RecordingResolution::Ledger.record!(listener: owner, scrobble: play, scope: :surface, mode: "resolved",
      reason: "Fixture recording assignment", recording:, assessment: nil, metadata: {})
  end
end
tithe_surface = RecordingResolution::Ledger.attach!(tithe)
tithe_claims = tithe.payload.slice(*RecordingResolution::PilotRunner::CLAIM_FIELDS)
tithe_group = RecordingResolution::Group.create!(surface_id: tithe_surface.id, version: RecordingResolution::Ledger::VERSION, claims: tithe_claims)
tithe_evidence = { "candidates" => [ tithe_recording ], "construction_editions" => tithe_editions, "source_claims" => tithe_claims,
  "recording_publications" => { tithe_recording.fetch("id") => { "original_groups" => [ original.dig("release-group", "id") ] } } }
RecordingResolution::Assessment.create!(group_id: tithe_group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
  digest: Digest::SHA256.hexdigest(tithe_evidence.to_json), actor: "fixture", evidence: tithe_evidence)

if ENV["MUZEUM_BROWSER_PERFORMANCE"] == "1"
  hot = RecordingResolution::Investigation.new(owner, Scrobble.find(293212)).group(RecordingResolution::Ledger.attach!(Scrobble.find(293212)))
  { 294698 => "Reported album", 294699 => "Pending evidence" }.each do |id, album|
    play = Scrobble.create!(id:, user: owner, lastfm_account: owner.source_account, played_at: Time.utc(2026, 11, 25),
      payload: { "artist_name" => "Chappell Roan", "track_name" => "HOT TO GO!", "album_name" => album })
    surface = RecordingResolution::Ledger.attach!(play)
    claims = play.payload.slice(*RecordingResolution::PilotRunner::CLAIM_FIELDS)
    group = RecordingResolution::Group.create!(surface_id: surface.id, version: RecordingResolution::Ledger::VERSION, claims:)
    if id == 294698
      final = RecordingResolution::Assessment.find_by!(group_id: hot.id)
      payload = final.evidence.merge("source_claims" => claims)
      RecordingResolution::Assessment.create!(group_id: group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
        digest: Digest::SHA256.hexdigest(payload.to_json), actor: "fixture", evidence: payload)
    else
      CatalogImport.create!(kind: "recording_investigation", entity_id: group.id, due_at: Time.current,
        state: "incomplete", failure: "Original release verification is incomplete.")
    end
  end
end

success = nil
2.times do |index|
  success_play = Scrobble.create!(id: index.zero? ? 293232 : 295290, user: owner, lastfm_account: owner.source_account,
    played_at: Time.utc(2026, 11, 25) - index.hours,
    payload: { "artist_name" => "Interpol", "album_name" => "Interpol", "track_name" => "Success" })
  success ||= success_play
end
success_surface = RecordingResolution::Ledger.attach!(success)
success_group = RecordingResolution::Group.create!(surface_id: success_surface.id, claims: {}, version: RecordingResolution::Ledger::VERSION)
success_evidence = JSON.parse(Rails.root.join("spec/fixtures/recording_resolution/success_assessment_436.json").read)
RecordingResolution::Assessment.create!(group_id: success_group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
  digest: Digest::SHA256.hexdigest(success_evidence.to_json), actor: "fixture", evidence: success_evidence)
CatalogImport.create!(kind: RecordingResolution::Investigation::KIND, entity_id: success_group.id, state: "imported", due_at: Time.current)

iron = Scrobble.create!(id: 293207, user: owner, lastfm_account: owner.source_account, played_at: Time.utc(2026, 11, 24),
  payload: { "artist_name" => "Black Sabbath", "album_name" => "Paranoid (Remaster)", "track_name" => "Iron Man - 2012 - Remaster" })
iron_surface = RecordingResolution::Ledger.attach!(iron)
iron_group = RecordingResolution::Group.create!(surface_id: iron_surface.id, claims: {}, version: RecordingResolution::Ledger::VERSION)
iron_evidence = JSON.parse(Rails.root.join("spec/fixtures/recording_resolution/iron_man_assessment_438.json").read)
RecordingResolution::Assessment.create!(group_id: iron_group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
  digest: Digest::SHA256.hexdigest(iron_evidence.to_json), actor: "fixture", evidence: iron_evidence)

2.times do |index|
  Scrobble.create!(user: owner, lastfm_account: owner.source_account, played_at: Time.utc(2026, 11, 26) - index.hours,
    payload: { track_name: "Disposable play removal", artist_name: "Disposable artist" })
end

PublicCatalogSnapshot.refresh!
RecordingResolution::Dashboard.new(owner).refresh!
