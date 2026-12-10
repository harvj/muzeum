require "rails_helper"
require_relative "../support/public_profile_fixture"

RSpec.describe PublicCatalogSnapshot do
  include PublicProfileFixture

  it "counts exact imported surfaces once, applies effective decisions, and uses shared colors only" do
    fixture = listening_profile_fixture
    owner = fixture.fetch(:owner)
    resolved = fixture.fetch(:resolved)
    owner.scrobbles.create!(played_at: resolved.played_at + 1.minute, payload: resolved.payload)
    artist = fixture.fetch(:artist)
    Artist.create!(name: "Undecided")
    MusicalIdentityDecision.create!(entity: artist, user: owner, colors: %w[brown salmon])
    MusicalIdentityDecision.create!(entity: artist, user: owner, personal: true, colors: %w[blue])

    snapshot = described_class.build
    expect(snapshot.fetch("surfaces")).to eq("total" => 2, "resolved" => 1)
    expect(snapshot.fetch("catalog")).to eq("Artists" => 2, "Songs" => 0, "Recordings" => 2, "Releases" => 1)
    expect(snapshot.fetch("character")).to include("single" => 0, "dual" => 1, "unassigned" => 1)
    expect(snapshot.dig("character", "primary")).to include("brown" => 1, "salmon" => 0, "blue" => 0, "neutral" => 1)
    expect(snapshot.to_json).not_to include("qalephd", "Harbor Lights", "Private fixture rationale")

    head = RecordingResolution::Decision.find_by!(scrobble_id: resolved.id)
    RecordingResolution::Ledger.record!(listener: owner, scrobble: resolved, scope: :scrobble,
      mode: "unresolved", reason: "Remove effective assignment", expected_head: head.id)
    expect(described_class.build.fetch("surfaces")).to eq("total" => 2, "resolved" => 0)
  end

  it "publishes a bounded projection and preserves the first actual measurement of each day" do
    Dir.mktmpdir do |path|
      directory = Pathname(path)
      expect(described_class.read(directory:)).to be_nil
      described_class.refresh!(directory:)
      Artist.create!(name: "New canonical Artist")
      described_class.refresh!(directory:)

      expect(described_class.read(directory:).dig("catalog", "Artists")).to eq(1)
      history = directory.join("history").children
      expect(history.size).to eq(1)
      expect(JSON.parse(history.first.read).dig("catalog", "Artists")).to eq(0)
    end
  end
end
