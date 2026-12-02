require "rails_helper"

RSpec.describe PublicationEvidence::Search do
  it "limits discovery to the storefront and separates no match from failure" do
    query = { term: "Example Band Example Sessions", country: "US", media: "music", entity: "album", limit: "8" }
    stub = stub_request(:get, described_class::ENDPOINT).with(query:).to_return(
      { status: 200, body: { results: [
        { wrapperType: "collection", artistName: "Example Band", collectionName: "Example Sessions",
          collectionViewUrl: "https://music.apple.com/us/album/example-sessions/123" },
        { wrapperType: "collection", artistName: "Unrelated Band", collectionName: "Example Sessions",
          collectionViewUrl: "https://music.apple.com/us/album/example-sessions/456" }
      ] }.to_json },
      { status: 503, body: "" })
    allow(Rails.cache).to receive(:fetch).and_yield

    result = described_class.call(artist: "Example Band", album: "Example Sessions")
    expect(result).to include("state" => "checked", "storefront" => "US")
    expect(result.fetch("results").pluck("url")).to eq([ "https://music.apple.com/us/album/example-sessions/123" ])
    expect(described_class.call(artist: "Example Band", album: "Example Sessions")).to eq("state" => "unavailable")
    expect(stub).to have_been_requested.twice
  end
end
