require "rails_helper"

RSpec.describe CanonicalCatalog::InvestigationIdentity do
  it "enriches existing artist and recording IDs from direct provider assertions and flags conflicts" do
    artist = Artist.create!(name: "Example")
    recording = Recording.create!(title: "Example song")
    RecordingArtist.create!(recording:, artist:, position: 1)
    artist_url = "https://open.spotify.com/artist/#{'a' * 22}"
    track_url = "https://open.spotify.com/track/#{'b' * 22}"
    now = Time.current.iso8601
    [ [ artist, artist_url ], [ recording, track_url ] ].each do |entity, url|
      CanonicalCatalog::ExternalIdentity.associate!(entity:, provider: "spotify", external_id: url.split("/").last,
        evidence: { "source_url" => url, "retrieved_at" => now, "assertions" => { "url" => url } })
    end
    artist_id = SecureRandom.uuid
    recording_id = SecureRandom.uuid
    evidence = {
      "verified_provider_artists" => [ { "id" => artist_id, "spotify_identity_urls" => [ artist_url ] } ],
      "verified_recording" => { "id" => recording_id, "spotify_identity_urls" => [ track_url ] }
    }
    provenance = [
      { "endpoint" => "/ws/2/artist/#{artist_id}", "retrieved_at" => now },
      { "endpoint" => "/ws/2/recording/#{recording_id}", "retrieved_at" => now }
    ]
    expect(described_class.call(evidence, provenance: [])).to be_nil
    expect do
      result = described_class.call(evidence, provenance:)
      expect(result.fetch("associations").pluck("catalog_id")).to eq([ artist.id, recording.id ])
    end.not_to change { [ Artist.count, Recording.count, RecordingResolution::Decision.count, CatalogTrackSlot.count ] }
    expect(CanonicalCatalog::ExternalIdentity.musicbrainz_targets("recording", [ recording_id ])).to eq(recording_id => recording.id)

    surface = Struct.new(:artist, :track, :album).new("Example", "Example song", "")
    expect(RecordingResolution::LocalCandidates.catalog_identity(surface)).to include(artist_mbid: artist_id, recording_mbid: recording_id)
    expect(RecordingResolution::LocalCandidates.call(surface).sole).to include("id" => recording_id)

    conflict_id = Recording.create!(title: "Other", mbid: SecureRandom.uuid).mbid
    evidence["verified_recording"]["id"] = conflict_id
    provenance.last["endpoint"] = "/ws/2/recording/#{conflict_id}"
    expect(described_class.call(evidence, provenance:).fetch("review_required").pluck("mbid")).to eq([ conflict_id ])
  end
end
