abort "Disposable archive database required" unless ENV.fetch("DATABASE_URL").end_with?("/muzeum_browser_rc093_release")

subject = JSON.parse(File.read(File.join(ENV.fetch("MUZEUM_BROWSER_WORK"), "identity.json"))).fetch("subject").to_s
owner = User.find_by!(oidc_subject: subject)
directory = Rails.root.join("spec/fixtures/musicbrainz/discovery")
candidate = JSON.parse(directory.join("pigs-retained.json").read).fetch("candidates").sole
edition = JSON.parse(directory.join("cypress-hill-original.json").read)
edition_id = edition.fetch("id")
recording_id = candidate.fetch("id")
group_id = edition.dig("release-group", "id")
blocked = { "endpoint" => "/ws/2/release/1a87a750-7f3f-42f4-bb19-749bb0c27111",
  "message" => "musicbrainz unavailable (503)", "http_status" => 503, "retry_exhausted" => true }

%w[ready incomplete unavailable].each_with_index do |state, index|
  payload = { "artist_name" => "Cypress Hill", "track_name" => "Pigs", "album_name" => "Cypress Hill" }
  payload["album_mbid"] = "00000000-0000-4000-8000-00000000000#{index}" unless index.zero?
  play = Scrobble.create!(id: 299900 + index, user: owner, lastfm_account: owner.source_account,
    played_at: Time.utc(2026, 11, 24) - index.hours, payload:)
  surface = RecordingResolution::Ledger.attach!(play)
  claims = play.payload.slice(*RecordingResolution::PilotRunner::CLAIM_FIELDS)
  group = RecordingResolution::Group.create!(surface_id: surface.id, version: RecordingResolution::Ledger::VERSION, claims:)
  evidence = { "source_claims" => claims, "candidates" => [ candidate ] }
  case state
  when "ready"
    evidence["construction_editions"] = [ edition ]
    evidence.merge!(JSON.parse(Rails.root.join("spec/fixtures/recording_resolution/pigs_publication_assessment_481.json").read))
    failure = "Original release verification is incomplete. Track listing is empty, exceeds the import limit, or has conflicting positions."
  when "incomplete"
    evidence["release_lookup_errors"] = [ { "edition_mbid" => edition_id, "http_status" => 503 } ]
    failure = "Release verification is incomplete. The complete original tracklist is still required."
  when "unavailable"
    evidence["partial"] = true
    evidence["reason_details"] = { "provider_temporarily_unavailable" => blocked }
    failure = blocked.fetch("message")
  end

  RecordingResolution::Assessment.create!(group_id: group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
    digest: Digest::SHA256.hexdigest(evidence.to_json), actor: "fixture", evidence:)
  CatalogImport.create!(kind: RecordingResolution::Investigation::KIND, entity_id: group.id,
    context: { "observation_id" => play.id, "requester_id" => owner.id }, due_at: Time.current,
    state: state == "unavailable" ? "failed" : "incomplete", failure:)
end

play = Scrobble.create!(id: 299903, user: owner, lastfm_account: owner.source_account, played_at: Time.utc(2026, 11, 24),
  payload: { "artist_name" => "Disposable artist", "album_name" => "Disposable album", "track_name" => "Progress observation" })
surface = RecordingResolution::Ledger.attach!(play)
group = RecordingResolution::Group.create!(surface_id: surface.id, version: RecordingResolution::Ledger::VERSION,
  claims: play.payload.slice(*RecordingResolution::PilotRunner::CLAIM_FIELDS))
CatalogImport.create!(kind: RecordingResolution::Investigation::KIND, entity_id: group.id,
  context: { "observation_id" => play.id, "requester_id" => owner.id }, due_at: Time.current,
  state: "refreshing", lease_token: SecureRandom.uuid, lease_until: 4.minutes.from_now)
