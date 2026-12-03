require "rails_helper"

RSpec.describe RecordingResolution::PublicationContext do
  Surface = Struct.new(:artist, :album, :track, keyword_init: true)
  let(:cases) { JSON.parse(Rails.root.join("spec/fixtures/recording_resolution/leisure_context.json").read) }
  let(:group) { "6ef2736f-e68b-3512-97e5-0b5003fd3d9a" }
  let(:designated) { "d550f756-9e71-3e6b-8492-84a37154c10f" }

  {
    293138 => [ "c3820526-1b1d-4852-b8ee-9fb909ddafb0", "5930d9ec-2d90-45e4-8176-f3e2e84d8987", 10, 8 ],
    293146 => [ "1c14202a-2ea7-4aff-bc41-6c97eb8a45e8", "3f08ad45-0c00-436e-b737-80c137d4e081", 1, 1 ]
  }.each do |observation, (preferred, alternative, position, alternate_position)|
    it "prefers the existing recording on the checked Leisure program for #{observation}" do
      row = cases.find { |item| item["observation"] == observation }
      surface = Surface.new(**row.fetch("surface").symbolize_keys)
      evidence = row.fetch("evidence").merge("contextual_ranking" => true,
        "canonical_publication" => { "edition_mbid" => designated, "release_group_mbid" => group })
      evidence.fetch("candidates").find { |item| item["id"] == preferred }["local_release_context"] = { "edition_mbid" => designated }
      ranks = RecordingResolution::Ranking.call(surface, evidence, source_hints: true)
      expect(ranks.first(2).pluck("recording_mbid")).to eq([ preferred, alternative ])
      expect(ranks.first.dig("inputs", "relevant_publication", "provenance")).to include(
        a_hash_including("id" => designated, "position" => position))
      expect(ranks.second.dig("inputs", "relevant_publication", "provenance")).to include(
        a_hash_including("disputed" => true, "position" => alternate_position))
      expect(ranks.select { |rank| rank.dig("catalog", "video") }).to all(
        include("inputs" => a_hash_including("version" => a_hash_including("state" => "contradictory"))))
    end
  end

  it "uses a checked album caption and distinguishes live performances known only through publication evidence" do
    surface = Surface.new(artist: "The Example-Band", album: "Studio Album", track: "Short Title")
    credit = [ { "name" => "The Example‐Band", "artist" => { "id" => SecureRandom.uuid } } ]
    recordings = [ "(I Heard a) Short Title", "Short Title" ].map do |title|
      { "id" => SecureRandom.uuid, "title" => title, "artist-credit" => credit }
    end
    editions = [ surface.album, "Concert Archive" ].zip(recordings).map do |title, recording|
      group = { "id" => SecureRandom.uuid, "title" => title, "secondary-types" => title == surface.album ? [] : [ "Live" ] }
      { "id" => SecureRandom.uuid, "title" => title, "date" => "1990", "status" => "Official", "release-group" => group,
        "media" => [ { "position" => 1, "track-count" => 1, "tracks" => [
          { "id" => SecureRandom.uuid, "position" => 1, "title" => recording["title"], "recording" => recording }
        ] } ] }
    end
    evidence = { "contextual_ranking" => true, "construction_editions" => editions, "candidates" => recordings }
    ranks = RecordingResolution::Ranking.call(surface, evidence, source_hints: true)
    expect(ranks.pluck("recording_mbid")).to eq(recordings.pluck("id"))
    expect(ranks.first.dig("inputs", "relevant_publication", "state")).to eq("positive")
    expect(ranks.last.dig("inputs", "version", "state")).to eq("contradictory")
    surface.album = "Concert Archive"
    expect(RecordingResolution::Ranking.call(surface, evidence, source_hints: true).first.dig("inputs", "version", "state")).to eq("positive")
    recordings.last["video"] = true
    live_rank = RecordingResolution::Ranking.call(surface, evidence, source_hints: true).find { |rank| rank["recording_mbid"] == recordings.last["id"] }
    expect(live_rank.dig("inputs", "version", "state")).to eq("contradictory")
  end

  it "uses the original program of a numbered anniversary deluxe edition as recording evidence" do
    title = "Example Album (25th Anniversary Deluxe Edition)"
    expect(RecordingResolution::DiscoveryTitle.album_base(title)).to eq("Example Album")
    expect(RecordingResolution::DiscoveryTitle.release_context?(title, { "title" => "Example Album" })).to be(true)
    expect(RecordingResolution::DiscoveryTitle.album_base("Example Album (Live in Prague)")).to eq("Example Album (Live in Prague)")
  end

  it "ignores incomplete tracklists and does not turn a live subtitle into a mastering qualifier" do
    row = cases.first
    edition = row.dig("evidence", "construction_editions").first.deep_dup
    edition.fetch("media").first["track-count"] += 1
    surface = Surface.new(**row.fetch("surface").symbolize_keys)
    match = row.dig("evidence", "candidates").first.fetch("id")
    expect(described_class.new(surface, "construction_editions" => [ edition ]).matches(match, surface.track)).to be_empty
    %w[Live Acoustic Remix Edit].each do |version|
      title = "High Cool - #{version}"
      interpretation = RecordingResolution::TitleInterpretation.call(title)
      expect(RecordingResolution::TitleInterpretation.slot_match?(title, "High Cool", interpretation)).to be(false)
    end
  end
end
