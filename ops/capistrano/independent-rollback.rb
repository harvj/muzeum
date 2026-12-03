case ARGV.fetch(0)
when "seed"
  listener = User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "recovery-example")
  account = LastfmAccount.associate!(listener, "recovery-example")
  play = Scrobble.create!(user: listener, lastfm_account: account, played_at: 1.day.ago,
    payload: {"artist_name" => "Example", "album_name" => "Sample", "track_name" => "Sample"})
  url = "https://open.spotify.com/artist/#{'a' * 22}"
  publication = CanonicalCatalog::IndependentPublication.new(
    "source_url" => "https://example.org/release/sample", "type" => "single", "title" => "Sample",
    "date" => "2025-09-17", "track_count" => "1", "credits" => "Example | #{url}",
    "tracks" => "Sample | 2:12 | https://example.org/track/sample")
  publication.admit!(listener:, observation: play, expected_head: nil, expected_count: 1,
    expected_targets: publication.fingerprint(publication.targets), workspace: RecordingResolution::Workspace.new(listener),
    research: {"musicbrainz_coverage" => "incomplete"})
  mbid = "360240d4-54f2-4f27-84dc-ad308498838b"
  CanonicalCatalog::ExternalIdentity.enrich!(provider: "musicbrainz", entity_kind: "artist", external_id: mbid,
    corroborating: [{provider: "spotify", external_id: "a" * 22}],
    evidence: {"source_url" => "https://musicbrainz.org/artist/#{mbid}", "retrieved_at" => Time.current.iso8601,
      "assertions" => {"spotify_artist" => url}})
  raise "Expected the writer enabled in the disposable candidate" unless CanonicalCatalog::IndependentPublication.enabled?
when "verify"
  ENV["MUZEUM_INDEPENDENT_ADMISSION"] = "1"
  reader = Rails.root.join("REVISION").read.strip == "485ac0536be00ffb6033a3adb922f98f3c783537"
  raise "Unexpected admission state" if CanonicalCatalog::IndependentPublication.enabled? == reader
else
  abort "Expected seed or verify"
end
artist = Artist.find_by!(name: "Example")
publication = Release.find_by!(title: "Sample")
track = publication.catalog_track_slots.sole
user = User.find_by!(oidc_subject: "recovery-example")
play = user.scrobbles.sole
attribution = RecordingResolution::Ledger.effective(user).find(play.id)
alias_id = CanonicalCatalog::ExternalIdentity.resolve(provider: "musicbrainz", entity_kind: "artist",
  external_id: "360240d4-54f2-4f27-84dc-ad308498838b").id
raise "Restored identity or attribution disagrees" unless alias_id == artist.id && attribution.effective_recording_id == track.recording_id
puts "REHEARSAL #{[artist.id, publication.id, track.id, track.recording_id, attribution.effective_recording_id, Song.count, CatalogExternalIdentity.count].join(':')}"
