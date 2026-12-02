require "rails_helper"

RSpec.describe "Credit-aware publication qualification" do
  def fixture(name)
    JSON.parse(Rails.root.join("spec/fixtures/recording_resolution/credit_publications/#{name}.json").read)
  end

  def qualification(recording, editions, retained:)
    client = instance_double(Clients::Musicbrainz)
    session = double
    allow(client).to receive(:verify_recording).with(session, recording, catalog: true).and_return("data" => { "id" => recording })
    allow(client).to receive(:recording_releases).with(session, recording, limit: 25).and_return(editions)
    allow(client).to receive(:collection_editions).with(session, anything, limit: 25) do |_, group|
      editions.select { |row| row.dig("release-group", "id") == group }
    end
    allow(client).to receive(:edition).with(session, anything, catalog: true) do |_, id|
      editions.find { |edition| edition["id"] == id }
    end
    [ RecordingResolution::RecordingOrigins.new(client, session).call([ recording ], retained:), client ]
  end

  it "qualifies the retained status-null collaborative edition with the exact complete tracklist" do
    edition = fixture("never_eternal_edition")
    recording = edition.dig("media", 0, "tracks", 0, "recording", "id")
    evidence, client = qualification(recording, [ edition ], retained: [ edition ])
    proposal = CanonicalCatalog::ReviewedConstruction.for(double(evidence:), recording).sole
    expect(proposal.construction.base.data.fetch("status")).to be_nil
    expect(proposal.construction.base.slots.size).to eq(8)
    expect(proposal.construction.base.data.fetch("artist-credit").pluck("name")).to eq([ "Disappears", "Steve Shelley", "White/Light" ])
    expect(evidence.dig("recording_publications", recording, "verified_publications", 0, "publication_corroboration", "url")).to include("bandcamp")
    expect(client).not_to have_received(:edition)
  end

  it "rebuilds an obsolete empty publication result through reassessment without a provider call" do
    edition = fixture("never_eternal_edition")
    source = edition.dig("media", 0, "tracks", 0, "recording")
    recording = source.fetch("id")
    user = User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "retained-qualification")
    LastfmAccount.associate!(user, "retained-qualification")
    payload = { "artist_name" => "Disappears", "album_name" => edition.fetch("title"), "track_name" => source.fetch("title") }
    play = Scrobble.create!(user:, lastfm_account: user.source_account, played_at: 1.day.ago, payload:)
    surface = RecordingResolution::Ledger.attach!(play)
    claims = payload.slice(*RecordingResolution::PilotRunner::CLAIM_FIELDS)
    group = RecordingResolution::Group.create!(surface_id: surface.id, claims:, version: RecordingResolution::Ledger::VERSION)
    history = { "verified_recording" => source, "original_groups" => [], "checked_at" => Time.current.utc.iso8601 }
    evidence = { "recording_publications" => { recording => history }, "candidates" => [ source ],
      "construction_editions" => [ edition ], "discovery_version" => RecordingResolution::Evaluator::DISCOVERY_VERSION,
      "credit_publication_qualification" => true }
    prior = RecordingResolution::Assessment.create!(group_id: group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
      actor: "fixture", digest: SecureRandom.hex(32), evidence:)
    request = CatalogImport.request!(RecordingResolution::Investigation::KIND, group.id,
      { "observation_id" => play.id, "requester_id" => user.id, "refresh" => true, "reassessment_id" => prior.id })
    allow(Clients::Musicbrainz).to receive(:new).and_return(instance_double(Clients::Musicbrainz))
    session = instance_double(RecordingResolution::ProviderSession, provenance: [])

    CanonicalCatalog::Processor.new(request, session_factory: ->(*) { session }).call

    expect(request.reload.state).to eq("imported"), request.failure
    current = RecordingResolution::Assessment.where(group_id: group.id).order(id: :desc).first!
    expect(current.id).not_to eq(prior.id)
    expect(prior.reload.evidence).to eq(evidence)
    expect(current.evidence.dig("recording_publications", recording, "derivation")).to eq(RecordingResolution::RecordingOrigins::DERIVATION)
    proposal = CanonicalCatalog::ReviewedConstruction.for(current, recording).sole
    expect(proposal.construction.base.data.fetch("status")).to be_nil
    expect(proposal.construction.base.slots.size).to eq(8)
  end

  it "accepts both credited guests, retains the two Pop 2 identities, and verifies the earlier single" do
    retained = fixture("pop2")
    observed = Struct.new(:artist, :track, :album).new("Charli xcx", "Out of My Head (feat. Tove Lo and ALMA)", "Pop 2")
    expected = %w[f626e50f-d91a-4dcb-86d3-e81bed93dbf6 5e23ac37-06f4-42ff-b7f3-f76b44ef4111]
    rank = RecordingResolution::Ranking.call(observed, retained, source_hints: true)
    expect(rank.pluck("recording_mbid")).to match_array(expected)
    expect(rank.map { |row| row.dig("inputs", "title", "state") }.uniq).to eq([ "positive" ])
    expect(rank.map { |row| row.dig("inputs", "edition_slot", "state") }.uniq).to eq([ "positive" ])
    single = fixture("pop2_single")
    pop = retained.fetch("construction_editions")
    evidence, client = qualification(expected.first, pop + [ single ], retained: pop)
    publication = evidence.fetch("recording_publications").fetch(expected.first)
    expect(publication.dig("earliest_publication", "date")).to eq("2017-12-08")
    proposals = CanonicalCatalog::ReviewedConstruction.for(double(evidence:), expected.first)
    expect(proposals.map { |proposal| proposal.construction.base.data["id"] }).to include(single["id"], "a37ef171-cdf1-456a-96be-4a38b74ce225")
    expect(client).to have_received(:edition).with(anything, single["id"], catalog: true)
    expect(client).not_to have_received(:edition).with(anything, "a37ef171-cdf1-456a-96be-4a38b74ce225", catalog: true)
  end

  it "uses complete credit names, aliases, and distinct guest identities" do
    artist = ->(name, aliases = []) { { "name" => name, "artist" => { "id" => SecureRandom.uuid, "aliases" => aliases.map { |value| { "name" => value } } } } }
    lead = artist.call("Lead")
    duo = artist.call("Simon and Garfunkel")
    guest = artist.call("Guest", [ "Alias" ])
    compare = ->(caption, credits) { RecordingResolution::DiscoveryTitle.recording_comparison(caption, "Song", credits) }
    expect(compare.call("Song (feat. Simon and Garfunkel)", [ lead, duo ])).to eq(:match)
    expect(compare.call("Song (feat. Simon and Garfunkel & Alias)", [ lead, duo, guest ])).to eq(:match)
    expect(compare.call("Song (feat. Guest and Guest)", [ lead, guest ])).to eq(:missing_credit)
    expect(compare.call("Song (feat. Unknown)", [ lead ])).to eq(:missing_credit)
    expect(compare.call("Song (feat. Unknown)", [ lead, guest ])).to eq(:conflicting_credit)
  end

  it "requires a complete edition and weighs a conflicting assertion independently" do
    edition = fixture("never_eternal_edition")
    rules = CanonicalCatalog::Edition
    expect(rules.publication_state(edition.merge("id" => SecureRandom.uuid))).to eq(:eligible)
    expect(rules.publication_state(edition.merge("artist-credit" => []))).to eq(:missing_status)
    expect(rules.publication_state(edition.merge("id" => SecureRandom.uuid, "status" => "Bootleg"))).to eq(:conflicting_status)
    expect(rules.publication_state(edition.merge("status" => "Bootleg"))).to eq(:eligible)
    incomplete = edition.deep_dup
    incomplete["media"].first["tracks"].pop
    expect { rules.new(incomplete, edition["id"]) }.to raise_error(CanonicalCatalog::Store::Unverified, /incomplete/)
  end
end
