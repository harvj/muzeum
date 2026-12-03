require "rails_helper"
require_relative "../../support/catalog_fixtures"

RSpec.describe "Version coverage in complementary discovery" do
  it "finds a stylized studio title on the verified album when the recording search yields only concerts" do
    edition = CatalogFixtures::Session.new.edition
    track = edition["media"].first["tracks"].first
    track["title"] = track["recording"]["title"] = "I ♥ the Signals"
    edition["media"].pop
    studio = track["recording"]
    live = [ "Vancouver", "Tokyo" ].map do |place|
      studio.merge("id" => SecureRandom.uuid, "title" => "I Love the Signals", "disambiguation" => "live in #{place}")
    end
    surface = RecordingResolution::RealCorpusEvaluation::Observation.new(artist: "Night Lines", album: "Night Drive", track: "I Love the Signals")
    session = instance_double(RecordingResolution::ProviderSession, provenance: [])
    evidence = RecordingResolution::Evaluator.new(session, discogs: nil, workspace: true, retained: [ edition ],
      retained_candidates: live, origins: false).call(surface, {})
    expect(evidence["candidates"].pluck("id")).to contain_exactly(studio["id"], *live.pluck("id"))
    expect(evidence["discovery_appearances"].fetch(studio["id"])).to include(include("track_title" => "I ♥ the Signals"))
    ranks = RecordingResolution::Ranking.call(surface, evidence.merge("contextual_ranking" => true), source_hints: true)
    expect(ranks.first["recording_mbid"]).to eq(studio["id"])
    expect(RecordingResolution::Ranking.incompatible_versions_only?(ranks.drop(1))).to be(true)
    expect(RecordingResolution::DiscoveryTitle.recording_match?(surface.track, studio["title"], studio["artist-credit"])).to be(false)
  end
end
