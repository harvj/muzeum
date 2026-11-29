require "json"
require ENV.fetch("MUZEUM_BROWSER_FIXTURE")

abort "Disposable archive database required" unless ENV.fetch("DATABASE_URL").end_with?("/muzeum_browser_acceptance")
fixture = Object.new.extend(PublicProfileFixture).listening_profile_fixture
subject = JSON.parse(File.read(File.join(ENV.fetch("MUZEUM_BROWSER_WORK"), "identity.json"))).fetch("subject").to_s
fixture.fetch(:owner).update!(oidc_subject: subject)
abort "Unexpected fixture publication" if ListeningProfile.published.exists?(id: fixture.fetch(:profile).id)


owner = fixture.fetch(:owner)
audit = Pathname("/tmp/muzeum089-audit")
projector = Clients::Musicbrainz.new
cases = [
  [293232, 2, "Interpol", "Interpol", "Success", nil, []],
  [293207, 7, "Black Sabbath", "Paranoid (Remaster)", "Iron Man - 2012 - Remaster", "a15e2d0a-efcb-4f4f-ad54-22a4879bbcf9",
    ["release-d820f080-845a-4525-8e46-087ce9f8cdda.json"]],
  [293224, 20, "Armani Caesar", "THE LIZ 2", "Paula Deen (feat. Westside Gunn)", "02ae34ec-cac2-42d9-af01-84a4c9ecb096",
    ["release-bdfac734-b024-4556-a216-5ad0fa3ce9e8.json", "paula-single.json"]],
  [293247, 5, "Tove Lo", "ESTRUS", "des fleurs x stromae", "b6924902-978f-47dc-9b73-0cb0e9cae7b0",
    ["des-fleurs-original.json"]]
]
cases.each do |id, count, artist, album, track, mbid, paths|
  payload = { "artist_name" => artist, "album_name" => album, "track_name" => track }
  observation = Array.new(count) do |index|
    Scrobble.create!(id: index.zero? ? id : id * 100 + index, user: owner, lastfm_account: owner.source_account,
      played_at: Time.utc(2026, 11, 25) - index.hours, payload:)
  end.first
  surface = RecordingResolution::Ledger.attach!(observation)
  group = RecordingResolution::Group.create!(surface_id: surface.id, version: RecordingResolution::Ledger::VERSION, claims: {})
  if paths.empty?
    evidence = JSON.parse(Rails.root.join("spec/fixtures/recording_resolution/success_assessment_380.json").read)
  else
    editions = paths.filter_map do |path|
      raw = audit.join(path).read
      projector.send(:project_edition, JSON.parse(raw)) if raw.present?
    end
    matching = editions.flat_map { |edition| edition.fetch("media").flat_map { |medium| medium.fetch("tracks").pluck("recording") } }
    recording = matching.find { |item| item["id"] == mbid }
    abort "Exact recording missing for #{id}" unless recording
    evidence = { "candidates" => [recording], "construction_editions" => editions,
      "recording_publications" => { mbid => { "verified_recording" => recording,
        "original_groups" => editions.map { |edition| edition.fetch("release-group").fetch("id") },
        "earliest_publication" => editions.min_by { |edition| edition.fetch("date") }.slice("id", "title", "date") } } }
    evidence["title_interpretation"] = RecordingResolution::TitleInterpretation.call(track)
  end
  RecordingResolution::Assessment.create!(group_id: group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
    digest: Digest::SHA256.hexdigest(evidence.to_json), actor: "fixture", evidence: evidence.merge("source_claims" => {}))
end
