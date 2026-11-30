abort "Disposable archive database required" unless ENV.fetch("DATABASE_URL").end_with?("/muzeum_browser_acceptance")
subject = JSON.parse(File.read(File.join(ENV.fetch("MUZEUM_BROWSER_WORK"), "identity.json"))).fetch("subject").to_s
owner = User.find_by!(oidc_subject: subject)
title = "Blood In Your Eyes (from GTAVI: The Album)"
recording = JSON.parse(Rails.root.join("spec/fixtures/musicbrainz/discovery/blood-in-your-eyes.json").read)
short_title = recording.fetch("title")
provider = Class.new do
  attr_reader :current_request
  def initialize(recording)
    @recording = recording
  end

  def get(_provider, path, params:)
    @current_request = { "endpoint" => path, "parameters" => params.stringify_keys }
    raise RecordingResolution::ProviderError.new("musicbrainz unavailable (503)", http_status: 503) unless @recording

    { "data" => yield({ "count" => 1, "offset" => 0, "recordings" => [ @recording ] }) }
  end
end
[recording, nil].each_with_index do |result, index|
  payload = { "artist_name" => "Tove Lo", "track_name" => title, "album_name" => title }
  payload["track_mbid"] = SecureRandom.uuid if index == 1
  play = Scrobble.create!(id: 299920 + index, user: owner, lastfm_account: owner.source_account, played_at: Time.utc(2026, 11, 24) - index.hours, payload:)
  surface = RecordingResolution::Ledger.attach!(play)
  claims = play.payload.slice(*RecordingResolution::PilotRunner::CLAIM_FIELDS)
  group = RecordingResolution::Group.create!(surface_id: surface.id, version: RecordingResolution::Ledger::VERSION, claims:)
  evidence = RecordingResolution::Evaluator.new(provider.new(result), discogs: nil, workspace: true, discover: false).call(surface, claims)
  RecordingResolution::Assessment.create!(group_id: group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
    digest: Digest::SHA256.hexdigest(evidence.to_json), actor: "fixture", evidence:)
  CatalogImport.create!(kind: RecordingResolution::Investigation::KIND, entity_id: group.id,
    context: { "observation_id" => play.id, "requester_id" => owner.id }, due_at: Time.current,
    state: "incomplete", failure: result ? "A verified release is still needed." : "Recording search was incomplete.")
end
