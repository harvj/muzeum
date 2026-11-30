require "rails_helper"

RSpec.describe RecordingResolution::Evaluator do
  let(:provider) { instance_double(Clients::Musicbrainz) }
  let(:session) { double(provenance: [], current_request: { "parameters" => { "query" => "retained recording search" } }) }

  before { allow(Clients::Musicbrainz).to receive(:new).and_return(provider) }

  def surface(artist, album, track)
    RecordingResolution::RealCorpusEvaluation::Observation.new(artist:, album:, track:)
  end

  def page(*recordings)
    { "recordings" => recordings, "count" => recordings.size, "offset" => 0 }
  end

  it "checks the precise studio recording for the double-delimited Iron Man remaster caption" do
    mbid = "a15e2d0a-efcb-4f4f-ad54-22a4879bbcf9"
    recording = { "id" => mbid, "title" => "Iron Man", "length" => 355293,
      "disambiguation" => "original stereo studio mix", "artist-credit" => [ { "name" => "Black Sabbath" } ] }
    expect(provider).to receive(:verify_recording).with(session, mbid, catalog: true).and_return("data" => recording)
    expect(provider).not_to receive(:candidate_page)
    result = described_class.new(session, discogs: nil, workspace: true, discover: false)
      .call(surface("Black Sabbath", "Paranoid (Remaster)", "Iron Man - 2012 - Remaster"), "track_mbid" => mbid)
    expect(result.dig("title_interpretation", "base_title")).to eq("Iron Man")
    expect(result.fetch("candidates").pluck("id")).to eq([ mbid ])
  end

  it "uses the checked album slot after the Paula Deen credited search returns a 503" do
    mbid = "02ae34ec-cac2-42d9-af01-84a4c9ecb096"
    edition_id = "bdfac734-b024-4556-a216-5ad0fa3ce9e8"
    track = "Paula Deen (feat. Westside Gunn)"
    credits = [ { "name" => "Armani Caesar" }, { "name" => "Westside Gunn" } ]
    recording = { "id" => mbid, "title" => "Paula Deen", "artist-credit" => credits }
    evidence = JSON.parse(Rails.root.join("spec/fixtures/recording_resolution/the_liz_2_assessment_59.json").read)
    evidence.fetch("media").sole.fetch("tracks").fetch(1)["recording"] = recording
    allow(provider).to receive(:candidate_page).with(session, artist: "Armani Caesar", title: track, catalog: true).and_return(page)
    allow(provider).to receive(:candidate_page).with(session, artist: "Armani Caesar", title: "Paula Deen",
      catalog: true, featured_artist: "Westside Gunn").and_raise(RecordingResolution::ProviderError.new("musicbrainz throttled (503)", http_status: 503))
    expect(provider).to receive(:edition).with(session, edition_id, catalog: true).and_return(evidence)

    result = described_class.new(session, discogs: nil, workspace: true, origins: false)
      .call(surface("Armani Caesar", "THE LIZ 2", track), "album_mbid" => edition_id)
    expect(result.fetch("recording_search_failures").pluck("http_status")).to eq([ 503 ])
    expect(result.fetch("candidates").sole).to include("id" => mbid, "release_discovery" => hash_including("position" => 2))
  end

  it "uses retained album evidence after an ordinary recording search returns 503" do
    edition = JSON.parse(Rails.root.join("spec/fixtures/musicbrainz/discovery/blur-leisure-us.json").read)
    recording = edition.dig("media", 0, "tracks", 11, "recording")
    expect(provider).to receive(:candidate_page).with(session, artist: "Blur", title: "Wear Me Down", catalog: true).once
      .and_raise(RecordingResolution::ProviderError.new("musicbrainz unavailable (503)", http_status: 503))
    expect(provider).not_to receive(:edition)
    expect(provider).not_to receive(:release_candidates)

    result = described_class.new(session, discogs: nil, workspace: true, origins: false,
      adaptive: true, retained: [ edition ]).call(surface("Blur", "Leisure", "Wear Me Down"), {})

    expect(result.fetch("recording_search_failures").pluck("http_status")).to eq([ 503 ])
    expect(result.fetch("candidates")).to include(hash_including("id" => recording.fetch("id"),
      "release_discovery" => hash_including("position" => 12)))
    expect(result.fetch("construction_editions").pluck("id")).to include(edition.fetch("id"))
  end

  it "replays the interrupted Pigs discovery using a complete original from the retained release references" do
    fixtures = Rails.root.join("spec/fixtures/musicbrainz/discovery")
    retained = JSON.parse(fixtures.join("pigs-retained.json").read).fetch("candidates")
    original = JSON.parse(fixtures.join("cypress-hill-original.json").read)
    recording_id = retained.sole.fetch("id")
    unavailable = RecordingResolution::ProviderError.new("musicbrainz unavailable (503)", http_status: 503)
    allow(provider).to receive(:edition).with(session, "1a87a750-7f3f-42f4-bb19-749bb0c27111", catalog: true).and_raise(unavailable)
    expect(provider).not_to receive(:candidate_page)
    expect(provider).not_to receive(:release_candidates)
    expect(provider).to receive(:edition).with(session, original.fetch("id"), catalog: true).once.and_return(original)
    result = described_class.new(session, discogs: nil, workspace: true, origins: false,
      retained_candidates: retained, review_alternative: true).call(surface("Cypress Hill", "Cypress Hill", "Pigs"), {})

    expect(provider).to receive(:verify_recording).with(session, recording_id, catalog: true).and_raise(unavailable)
    live_candidate = "7d93128b-639a-4d20-b7be-074964d8fe31"
    expect(provider).to receive(:verify_recording).with(session, live_candidate, catalog: true).and_raise(unavailable)
    result.merge!(RecordingResolution::RecordingOrigins.new(provider, session)
      .call([ recording_id, live_candidate ], retained: result.fetch("construction_editions")))
    expect(result.dig("recording_publications", recording_id)).to include("pending" => true)
    proposal = CanonicalCatalog::ReviewedConstruction.for(double(evidence: result), recording_id).sole
    expect(proposal.construction.base.slots.size).to eq(16)
    expect(proposal.construction.base.slots.first).to include(position: 1, source_recording_mbid: recording_id)
  end

  it "searches the short title first for the retained Tove Lo observation and rejects unrelated credits" do
    recording = JSON.parse(Rails.root.join("spec/fixtures/musicbrainz/discovery/blood-in-your-eyes.json").read)
    artist_mbid = recording.dig("artist-credit", 0, "artist", "id")
    wrong_credit = { "name" => "Tove Lo", "artist" => { "id" => SecureRandom.uuid, "name" => "Tove Lo" } }
    unrelated = recording.merge("id" => SecureRandom.uuid, "artist-credit" => [ wrong_credit ])
    exact = "Blood In Your Eyes (from GTAVI: The Album)"
    expect(provider).to receive(:candidate_page).with(session, artist: "Tove Lo", title: "Blood In Your Eyes",
      artist_mbid:, catalog: true).once.and_return(page(unrelated, recording))
    observation = surface("Tove Lo", exact, exact)
    result = described_class.new(session, discogs: nil, workspace: true, adaptive: true, catalog_identity: { artist_mbid: })
      .call(observation, {})

    expect(observation.track).to eq(exact)
    expect(result.fetch("candidates").sole).to include("id" => recording.fetch("id"),
      "adaptive_search" => hash_including("strategy" => "contextual_suffix", "title" => "Blood In Your Eyes"))
    ranks = RecordingResolution::Ranking.call(observation, result, source_hints: true)
    expect(ranks.sole.dig("inputs", "title", "state")).to eq("positive")
    expect(RecordingResolution::Ranking.recommended?(ranks)).to be(false)
    expect(CanonicalCatalog::ReviewedConstruction.for(double(evidence: result), recording.fetch("id"))).to be_empty
  end

  it "tries only the contextual base and the original spelling for another soundtrack caption" do
    title = "A New Day [from Another Film]"
    expect(provider).to receive(:candidate_page).with(session, artist: "Singer", title: "A New Day", catalog: true).ordered.and_return(page)
    expect(provider).to receive(:candidate_page).with(session, artist: "Singer", title:, catalog: true).ordered.and_return(page)
    result = described_class.new(session, discogs: nil, workspace: true, discover: false)
      .call(surface("Singer", nil, title), {})
    expect(result.fetch("recording_searches").pluck("returned")).to eq([ 0, 0 ])
  end

  it "keeps ordinary literal titles unchanged" do
    title = "A New Day (Again)"
    expect(provider).to receive(:candidate_page).with(session, artist: "Singer", title:, catalog: true).once.and_return(page)
    result = described_class.new(session, discogs: nil, workspace: true, discover: false)
      .call(surface("Singer", nil, title), {})
    expect(result).not_to have_key("contextual_title")
  end

  it "searches the MusicBrainz title with the credited guest for the des fleurs collaboration" do
    track = "des fleurs x stromae"
    credits = [ { "name" => "Tove Lo" }, { "name" => "Stromae" } ]
    recording = { "id" => "bdeafca9-940e-4bdc-8547-250c917f1091", "title" => "des fleurs", "artist-credit" => credits }
    allow(provider).to receive(:candidate_page).with(session, artist: "Tove Lo", title: track, catalog: true).and_return(page)
    expect(provider).to receive(:candidate_page).with(session, artist: "Tove Lo", title: "des fleurs",
      catalog: true, featured_artist: "stromae").and_return(page(recording))
    result = described_class.new(session, discogs: nil, workspace: true, discover: false).call(surface("Tove Lo", "ESTRUS", track), {})
    expect(result.fetch("candidates").pluck("id")).to eq([ recording.fetch("id") ])
    expect(RecordingResolution::DiscoveryTitle.recording_match?(track, "des fleurs", credits)).to be(true)
    expect(RecordingResolution::DiscoveryTitle.recording_match?(track, "des fleurs", credits.first(1))).to be(false)
  end
end
