require "rails_helper"

RSpec.describe PublicationEvidence::Preparation do
  it "retrieves only a Spotify title from its documented embed endpoint" do
    source = "https://open.spotify.com/album/1234567890123456789012"
    request = stub_request(:get, "https://open.spotify.com/oembed").with(query: { url: source, format: "json" })
      .to_return(status: 200, body: { title: "Example single", html: "<iframe></iframe>" }.to_json)

    prepared = described_class.call(source)
    expect(described_class.admission_fields(prepared)).to eq("source_url" => source, "title" => "Example single")
    expect(request).to have_been_requested.once
  end

  it "retains a SoundCloud caption without assuming the uploader is a credited artist" do
    source = "https://soundcloud.com/example/a-song"
    stub_request(:get, "https://soundcloud.com/oembed").with(query: { url: source, format: "json" })
      .to_return(status: 200, body: { title: "A song by Example", author_name: "Example" }.to_json)

    prepared = described_class.call(source)
    expect(prepared).to include(provider: "soundcloud", caption: "A song by Example")
    expect(described_class.admission_fields(prepared)).to eq("source_url" => source)
  end

  it "uses the Apple storefront and verifies the entire single-disc track order" do
    source = "https://music.apple.com/gb/album/example/123"
    records = [
      { wrapperType: "collection", collectionId: 123, artistId: 4, artistName: "Example",
        collectionName: "Example", trackCount: 2, releaseDate: "2025-09-17T00:00:00Z" },
      { wrapperType: "track", kind: "song", collectionId: 123, artistId: 4, artistName: "Example",
        trackId: 6, trackName: "Second", trackNumber: 2, discNumber: 1, trackTimeMillis: 140_000 },
      { wrapperType: "track", kind: "song", collectionId: 123, artistId: 4, artistName: "Example",
        trackId: 5, trackName: "First", trackNumber: 1, discNumber: 1, trackTimeMillis: 132_000 }
    ]
    stub_request(:get, "https://itunes.apple.com/lookup").with(query: { country: "GB", id: 123, entity: "song" })
      .to_return(body: { results: records }.to_json).then.to_return(body: { results: records.first(2) }.to_json)

    fields = described_class.admission_fields(described_class.call(source))
    expect(fields).to include("title" => "Example", "date" => "2025-09-17",
      "credits" => "Example | https://music.apple.com/gb/artist/4", "track_count" => 2)
    expect(fields.fetch("tracks").lines.map(&:strip)).to eq([
      "First | 2:12 | https://music.apple.com/gb/album/123?i=5",
      "Second | 2:20 | https://music.apple.com/gb/album/123?i=6"
    ])
    expect(described_class.admission_fields(described_class.call(source))).not_to have_key("tracks")
  end

  it "checks at most one Apple edition and preserves its provenance for a Spotify lead" do
    spotify = "https://open.spotify.com/album/1234567890123456789012"
    apple = "https://music.apple.com/us/album/example/123"
    stub_request(:get, "https://open.spotify.com/oembed").with(query: { url: spotify, format: "json" })
      .to_return(body: { title: "Example" }.to_json)
    search = { "results" => [ { "url" => apple } ], "storefront" => "US" }
    allow(PublicationEvidence::Search).to receive(:call).with(artist: "Performer", album: "Example").and_return(search)
    fields = { "title" => "Example", "credits" => "Performer | https://music.apple.com/us/artist/4",
      "tracks" => "Example | 2:12 | https://music.apple.com/us/album/123?i=5", "date" => "2025-09-17", "track_count" => 1 }
    allow(PublicationEvidence::AppleLookup).to receive(:call).with(URI.parse(apple)).once.and_return(fields)

    result = described_class.call(spotify, context: { artist: "Performer", album: "Example", track: "Example" })
    expect(result).to include(source_url: spotify, evidence_url: apple, corroboration: include("provider" => "apple", "assertions" => fields))
    expect(described_class.admission_fields(result)).to eq(fields.merge("source_url" => apple))
  end

  it "provides manual fallback for unsupported sources without fetching the supplied URL" do
    {
      "https://example.bandcamp.com/album/example" => "bandcamp",
      "https://example.org/recordings/example" => "website"
    }.each do |source, provider|
      request = stub_request(:get, source)
      expect(described_class.call(source)).to eq(source_url: source, provider:)
      expect(request).not_to have_been_requested
    end
    expect(described_class.call("https://user@example.org/album")).to be_nil
  end
end
