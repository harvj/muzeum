require "rails_helper"

RSpec.describe Musicbrainz::ReleaseSeed do
  it "accepts supported editorial changes and flags materially different credits, dates, versions and recording identifiers" do
    artist = SecureRandom.uuid
    recording = SecureRandom.uuid
    seed = described_class.new(title: "Example Artist - Studio Session", artist: "Example Artist", artist_mbid: artist,
      date: "2026-11-10", format: "Digital Media", type: "Single",
      tracklist: "A Song (Live) - Studio Session | 3:52 | #{recording}")
    data = { "title" => "Studio Session", "date" => "2026-11-10",
      "artist-credit" => [ { "name" => "Example artist’s official credit", "artist" => { "id" => artist } } ],
      "release-group" => { "primary-type" => "Single" }, "media" => [ { "format" => "Digital Media" } ] }
    slots = [ { title: "A Song (live)", duration_ms: 231_900, source_recording_mbid: recording } ]
    edition = Struct.new(:data, :slots).new(data, slots)
    expect(seed.publication_conflicts(edition)).to be_empty

    data["date"] = "2026-11-11"
    data["artist-credit"].first["artist"]["id"] = SecureRandom.uuid
    slots.first[:source_recording_mbid] = SecureRandom.uuid
    expect(seed.publication_conflicts(edition)).to include("artist credits", "publication date", "ordered tracks, durations, or recording identifiers")

    slots.first[:source_recording_mbid] = recording
    slots.first[:title] = "A Song (remix)"
    expect(seed.publication_conflicts(edition)).to include("ordered tracks, durations, or recording identifiers")
    slots.first[:title] = "A Song (live)"
    slots.first[:duration_ms] = 230_000
    expect(seed.publication_conflicts(edition)).to include("ordered tracks, durations, or recording identifiers")
  end
end
