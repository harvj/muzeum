require "rails_helper"

RSpec.describe RecordingResolution::EditionDiscovery do
  it "uses a returned edition with a different caption when its complete tracklist verifies the recording" do
    artist_id, edition_id, recording_id, group_id, track_id = Array.new(5) { SecureRandom.uuid }
    credit = { "name" => "Example Band", "artist" => { "id" => artist_id, "name" => "Example Band" } }
    recording = { "id" => recording_id, "title" => "Example Song (Live)", "artist-credit" => [ credit ] }
    track = { "id" => track_id, "title" => recording["title"], "position" => 1, "recording" => recording }
    edition = { "id" => edition_id, "title" => "Example Sessions", "status" => "Official", "date" => "2026",
      "release-group" => { "id" => group_id, "title" => "Example Sessions", "first-release-date" => "2026" },
      "media" => [ { "position" => 1, "track-count" => 1, "tracks" => [ track ] } ] }
    surface = Struct.new(:artist, :track, :album).new("Example Band", recording["title"], "Example Song")
    client = instance_double(Clients::Musicbrainz)
    session = instance_double(RecordingResolution::ProviderSession, provenance: [])
    discovery = described_class.new(client, session, artist_mbid: artist_id)
    candidates = discovery.call(surface, [], checked: nil, attempted: nil, search: false,
      contribution: true, preferred: edition_id, retained: [ edition ])
    expect(candidates.pluck("id")).to eq([ recording_id ])
    expect(discovery.release_errors).to be_empty

    edition["media"].first["track-count"] = 2
    expect(discovery.call(surface, [], checked: nil, attempted: nil, search: false,
      contribution: true, preferred: edition_id, retained: [ edition ])).to be_empty
    expect(discovery.release_errors.first).to include("edition_mbid" => edition_id)
  end
end
