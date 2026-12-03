require "rails_helper"
require_relative "../../support/narrow_stairs_fixture"
require_relative "../../support/guilt_show_fixture"

RSpec.describe RecordingResolution::RecordingOrigins do
  include NarrowStairsFixture
  include GuiltShowFixture

  let(:provider) { double(provenance: []) }
  let(:client) { instance_double(Clients::Musicbrainz) }

  def checked_history(ids, browse, editions)
    allow(client).to receive(:verify_recording).with(provider, anything, catalog: true) { |_, id| { "data" => { "id" => id } } }
    allow(client).to receive(:recording_releases).with(provider, anything, limit: 25) { |_, id| browse.fetch(id) }
    allow(client).to receive(:collection_editions).with(provider, anything, limit: 25) do |_, group|
      editions.select { |data| data.dig("release-group", "id") == group }
    end
    allow(client).to receive(:edition).with(provider, anything, catalog: true) { |_, id| editions.find { |row| row["id"] == id } }
    described_class.new(client, provider).call(ids, retained: editions.reverse.first(1))
  end

  it "keeps the real distinct compilation MBID separate and discovers the original album from the recording browse" do
    fixture = JSON.parse(Rails.root.join("spec/fixtures/musicbrainz/construction/narrow_stairs_recordings.json").read)
    album_recording = NarrowStairsFixture::RECORDING
    compilation_recording = "5dffd281-d913-4256-8816-7035d077183f"
    editions = narrow_stairs_editions
    browse = fixture.transform_values do |rows|
      rows.select { |row| row.dig("release-group", "id") == NarrowStairsFixture::GROUP || [ "Time Warner 2", "Indie/Rock Playlist: November 2008" ].include?(row["title"]) }
    end
    [ browse, browse.transform_values(&:reverse) ].each do |set|
      evidence = checked_history([ compilation_recording, album_recording ], set, editions)
      history = evidence.fetch("recording_publications")
      expect(history.dig(compilation_recording, "original_groups")).to be_empty
      expect(history.dig(compilation_recording, "earliest_publication", "date")).to eq("2009")
      expect(history.dig(album_recording, "original_groups")).to eq([ NarrowStairsFixture::GROUP ])
      expect(history.dig(album_recording, "edition_coverage", NarrowStairsFixture::GROUP, "verified"))
        .to include(NarrowStairsFixture::LATER, NarrowStairsFixture::ORIGINAL)
      expect(history.dig(album_recording, "earliest_publication", "date")).to eq("2008-05-13")
      expect(history.dig(album_recording, "appearances").pluck("title")).to include("Indie/Rock Playlist: November 2008")
      expect(history.dig(album_recording, "appearances").pluck("id")).to include(NarrowStairsFixture::LATER, NarrowStairsFixture::ORIGINAL)
      assessment = double(evidence:)
      proposal = CanonicalCatalog::ReviewedConstruction.for(assessment, album_recording).sole
      expect(proposal.construction.base.data["id"]).to eq(NarrowStairsFixture::ORIGINAL)
      expect(proposal.construction.base.slots.size).to eq(11)
      expect(proposal.construction.base.slots.third.dig(:recording, "id")).to eq(album_recording)
      expect(proposal.construction.additional_slots).to be_empty
    end
  end

  it "discovers the same studio recording from an album, a remaster, or a compilation without requiring the reported release" do
    album = narrow_stairs_editions.find { |row| row["id"] == NarrowStairsFixture::ORIGINAL }
    recording = NarrowStairsFixture::RECORDING
    remaster = album.merge("id" => SecureRandom.uuid, "title" => "Narrow Stairs (2011 Remaster)", "date" => "2011-01-25")
    compilation = album.merge("id" => SecureRandom.uuid, "title" => "Greatest Hits", "date" => "2012-01-25",
      "release-group" => { "id" => SecureRandom.uuid, "title" => "Greatest Hits", "first-release-date" => "2012-01-25",
        "primary-type" => "Album", "secondary-types" => [ "Compilation" ] })
    [ album, remaster, compilation ].each do |edition|
      surface = RecordingResolution::RealCorpusEvaluation::Observation.new(
        artist: "Death Cab for Cutie", album: edition.fetch("title"), track: "No Sunlight")
      omitted = album.dig("media", 0, "tracks", 2, "recording").merge("id" => SecureRandom.uuid, "disambiguation" => "2011 5.1 mix")
      discover = RecordingResolution::EditionDiscovery.new(client, provider)
      allow(client).to receive(:release_candidates).with(provider, artist: surface.artist,
        title: RecordingResolution::DiscoveryTitle.album_base(surface.album), artist_mbid: nil).and_return([])
      allow(client).to receive(:collection_editions).with(provider, edition.dig("release-group", "id"), limit: 25).and_return([ edition ])
      allow(client).to receive(:edition).with(provider, edition.fetch("id"), catalog: true).and_return(edition)
      hits = discover.call(surface, [ omitted ], checked: nil, attempted: nil, search: true, origins: false, recovering: true,
        retry_ids: [ edition.fetch("id") ])
      expect(hits.pluck("id")).to include(recording)
      evidence = checked_history([ recording ], { recording => [ album, compilation ] }, [ album, compilation ])
      recording_rank = RecordingResolution::Ranking.call(surface, evidence.merge("contextual_ranking" => true,
        "candidates" => [ omitted, hits.find { |row| row["id"] == recording } ]), source_hints: true)
      expect(recording_rank.first["recording_mbid"]).to eq(recording)
      expect(recording_rank.find { |row| row["recording_mbid"] == omitted["id"] }.dig("inputs", "version", "state")).to eq("contradictory")
      proposals = CanonicalCatalog::ReviewedConstruction.for(double(evidence:), recording)
      expect(CanonicalCatalog::ReleaseComparison.new(proposals).default_for(recording).construction.base.data["id"]).to eq(album["id"])
      expect(Release.count).to eq(0)
    end
  end

  it "keeps year-only and precise publication assertions without giving the year-only release precedence" do
    album = narrow_stairs_editions.find { |row| row["id"] == NarrowStairsFixture::ORIGINAL }
    album["date"] = "2008-12-31"
    album.fetch("release-group")["first-release-date"] = album["date"]
    recording = NarrowStairsFixture::RECORDING
    single = album.merge("id" => SecureRandom.uuid, "title" => "Undated day single", "date" => "2008",
      "release-group" => { "id" => SecureRandom.uuid, "title" => "Undated day single", "primary-type" => "Single",
        "first-release-date" => "2008" })
    evidence = checked_history([ recording ], { recording => [ single, album ] }, [ album, single ])
    history = evidence.dig("recording_publications", recording)
    expect(history.dig("earliest_publication", "date")).to eq(album["date"])
    expect(history.fetch("verified_publications").pluck("id", "precedence"))
      .to contain_exactly([ single["id"], "uncertain" ], [ album["id"], "uncertain" ])
    proposals = CanonicalCatalog::ReviewedConstruction.for(double(evidence:), recording)
    expect(CanonicalCatalog::ReleaseComparison.new(proposals).default_for(recording).construction.base.data["id"]).to eq(album["id"])
  end

  it "keeps a verified earlier single date separate from the original album date" do
    editions = narrow_stairs_editions
    recording = NarrowStairsFixture::RECORDING
    album = editions.find { |row| row["id"] == NarrowStairsFixture::ORIGINAL }
    track = album.dig("media", 0, "tracks", 2)
    single = album.merge("id" => SecureRandom.uuid, "title" => "Earlier single", "date" => "2008-04",
      "release-group" => { "id" => SecureRandom.uuid, "primary-type" => "Single", "title" => "Earlier single", "first-release-date" => "2008-04" },
      "media" => [ { "position" => 1, "track-count" => 1, "tracks" => [ track.merge("position" => 1) ] } ])
    history = checked_history([ recording ], { recording => [ single, album ] }, editions + [ single ])
    publication = history.fetch("recording_publications").fetch(recording)
    expect(publication.dig("earliest_publication", "date")).to eq("2008-04")
    expect(publication["original_groups"]).to contain_exactly(NarrowStairsFixture::GROUP, single.dig("release-group", "id"))
    expect(CanonicalCatalog::ReviewedConstruction.for(double(evidence: history), recording).map { |proposal| proposal.construction.base.data["date"] })
      .to contain_exactly("2008-04", "2008-05-13")
  end

  it "keeps the checked HOT TO GO! audio single and album when the later DJ-mix lookup exhausts the budget" do
    editions = JSON.parse(Rails.root.join("spec/fixtures/musicbrainz/construction/hot_to_go_editions.json").read)
    studio = "e619cd9d-ee35-4e37-8ee1-51b992ab95d7"
    mix = "57e19623-8924-4a49-9ede-9454df5acb89"
    album, single = editions
    [ album, single ].each do |edition|
      group = edition.dig("release-group", "id")
      allow(client).to receive(:collection_editions).with(provider, group, limit: 25).and_return([ edition ])
      allow(client).to receive(:edition).with(provider, edition.fetch("id"), catalog: true).and_return(edition)
    end
    allow(client).to receive(:verify_recording).with(provider, studio, catalog: true)
      .and_return("data" => { "id" => studio, "video" => false })
    allow(client).to receive(:recording_releases).with(provider, studio, limit: 25).and_return(editions)
    allow(client).to receive(:verify_recording).with(provider, mix, catalog: true)
      .and_raise(RecordingResolution::ProviderError::BudgetExhausted.new("Catalog import request limit reached", terminal: true))

    evidence = described_class.new(client, provider).call([ studio, mix ], retained: [ album ])

    expect(evidence.dig("recording_publications", mix)).to include("pending" => true,
      "error" => { "reason" => "Provider lookup budget exhausted" })
    expect(evidence.dig("recording_publications", studio, "earliest_publication", "date")).to eq("2023-08-11")
    proposals = CanonicalCatalog::ReviewedConstruction.for(double(evidence:), studio)
    expect(proposals.map { |proposal| [ proposal.construction.base.data["title"], proposal.construction.base.slots.size ] })
      .to contain_exactly([ "The Rise and Fall of a Midwest Princess", 14 ], [ "HOT TO GO!", 1 ])
  end

  it "keeps Guilt Show at 13 base tracks and admits the Japanese addition only when that recording is selected" do
    us, jp, = guilt_show_editions
    original = us.dig("media", 0, "tracks", 0, "recording", "id")
    addition = jp.dig("media", 0, "tracks", 13, "recording", "id")
    evidence = checked_history([ original, addition ], { original => [ us, jp ], addition => [ jp ] }, [ us, jp ])
    assessment = double(evidence:)
    expect(CanonicalCatalog::ReviewedConstruction.for(assessment, original).sole.construction.additional_slots).to be_empty
    proposal = CanonicalCatalog::ReviewedConstruction.for(assessment, addition).sole
    expect(proposal.construction.base.slots.size).to eq(13)
    expect(proposal.construction.additional_slots.sole).to include(position: 14, appearance_date: "2004-08-21")
  end

  it "admits an independently verified first-publication compilation without treating it as an album" do
    base = narrow_stairs_editions.find { |edition| edition["id"] == NarrowStairsFixture::ORIGINAL }
    recording = NarrowStairsFixture::RECORDING
    compilation = base.merge("id" => SecureRandom.uuid, "title" => "First publication",
      "release-group" => base.fetch("release-group").merge("id" => SecureRandom.uuid, "title" => "First publication",
        "secondary-types" => [ "Compilation" ]))
    evidence = checked_history([ recording ], { recording => [ compilation ] }, [ compilation ])
    history = evidence.fetch("recording_publications").fetch(recording)
    expect(history.fetch("verified_publications").sole).to include("id" => compilation["id"], "precedence" => "earliest")
    assessment = double(evidence:)
    proposal = CanonicalCatalog::ReviewedConstruction.for(assessment, recording).sole
    request = CatalogImport.create!(kind: "release_construction", entity_id: 1, due_at: Time.current, state: "imported")
    release = CanonicalCatalog::ReviewedConstruction.apply!(proposal, request, assessment)
    expect(release).to have_attributes(primary_type: "compilation", ingested_from_release_mbid: compilation["id"])
    expect(release.catalog_track_slots.base_sequence.count).to eq(11)
    expect(ReleaseRanking.new(nil, [ release ])).to be_include(release)
  end

  it "keeps an edition-level bootleg conflict from blocking verified studio publication" do
    original = narrow_stairs_editions.find { |edition| edition["id"] == NarrowStairsFixture::ORIGINAL }
    id = NarrowStairsFixture::RECORDING
    bootleg = original.merge("id" => SecureRandom.uuid, "title" => "Greatest Hits", "status" => "Bootleg",
      "release-group" => original.fetch("release-group").merge("id" => SecureRandom.uuid, "title" => "Greatest Hits",
        "secondary-types" => [ "Compilation" ]))
    evidence = checked_history([ id ], { id => [ bootleg, original ] }, [ bootleg, original ])
    history = evidence.fetch("recording_publications").fetch(id)
    expect(history.fetch("edition_conflicts").fetch(bootleg["id"])).to include("status" => "Bootleg")
    expect(history.fetch("pending_groups")).to be_empty
    expect(history.fetch("verified_publications").pluck("id")).to eq([ original["id"] ])
    expect(evidence.fetch("construction_editions").pluck("id")).to include(bootleg["id"])
  end

  it "verifies the Tove Lo single and keeps the later soundtrack as separate publication evidence" do
    client = Clients::Musicbrainz.new
    fixture = Rails.root.join("spec/fixtures/musicbrainz/construction/blood_in_your_eyes_editions.json")
    single, soundtrack = JSON.parse(fixture.read).map { |edition| client.send(:project_edition, edition) }
    id = single.dig("media", 0, "tracks", 0, "recording", "id")
    evidence = checked_history([ id ], { id => [ soundtrack, single ] }, [ single, soundtrack ])
    history = evidence.dig("recording_publications", id)
    expect(history.fetch("verified_publications").pluck("id", "precedence"))
      .to eq([ [ single["id"], "earliest" ], [ soundtrack["id"], "later" ] ])

    assessment = double(evidence:)
    proposals = CanonicalCatalog::ResolutionPlan.new(assessment, id, 1).proposals
    expect(proposals.size).to eq(2)
    expect(CanonicalCatalog::ReleaseComparison.new(proposals).comparisons).to be_empty
    single_proposal, soundtrack_proposal = proposals.sort_by { |proposal| proposal.construction.base.data["date"] }
    expect(single_proposal.construction.base.slots.size).to eq(1)
    expect(soundtrack_proposal.construction.base.slots[21][:source_recording_mbid]).to eq(id)
    expect(Release.count).to eq(0)
    request = CatalogImport.create!(kind: "release_construction", entity_id: 1, due_at: Time.current, state: "imported")
    release = CanonicalCatalog::ReviewedConstruction.apply!(soundtrack_proposal, request, assessment)
    expect(release).to have_attributes(secondary_type: "soundtrack", ingested_from_release_mbid: soundtrack["id"])
    expect(release.reload.artists.pluck(:name)).to eq([ "Various Artists" ])
    expect(release.catalog_track_slots.base_sequence.count).to eq(34)
    expect(Recording.find_by!(mbid: id).artists.pluck(:name)).to eq([ "Tove Lo" ])
    expect(CatalogRevision.find_by!(catalog_import: request, entity_type: "Release").evidence["musicbrainz_release_group"])
      .to include("primary-type" => "Album", "secondary-types" => [ "Soundtrack" ])
  end

  it "replays the production single 503 and malformed soundtrack edition, then reuses both recovered programs" do
    projector = Clients::Musicbrainz.new
    fixture = Rails.root.join("spec/fixtures/musicbrainz/construction/blood_in_your_eyes_editions.json")
    single, soundtrack = JSON.parse(fixture.read).map { |edition| projector.send(:project_edition, edition) }
    first = single.fetch("id")
    second = "c897b421-4045-4329-84a3-661a8ceb5eff"
    malformed = "0a096f71-93fb-4f43-98ca-1030c9118ba7"
    album = soundtrack.fetch("id")
    recording = single.dig("media", 0, "tracks", 0, "recording")
    id = recording.fetch("id")
    alternate = single.merge("id" => second)
    incomplete = soundtrack.merge("id" => malformed, "media" => [ { "position" => 1, "track-count" => 34, "tracks" => [] } ])
    single_group = single.dig("release-group", "id")
    album_group = soundtrack.dig("release-group", "id")
    expect(client).to receive(:verify_recording).with(provider, id, catalog: true).once
      .and_return("data" => recording.merge("releases" => [ single, alternate, soundtrack ]))
    expect(client).to receive(:recording_releases).with(provider, id, limit: 25).once.and_return([ soundtrack, single, alternate ])
    expect(client).to receive(:collection_editions).with(provider, single_group, limit: 25).once.and_return([ single, alternate ])
    expect(client).to receive(:collection_editions).with(provider, album_group, limit: 25).once.and_return([ incomplete, soundtrack ])
    expect(client).to receive(:edition).with(provider, first, catalog: true).twice
      .and_raise(RecordingResolution::ProviderError.new("MusicBrainz unavailable", http_status: 503))
    expect(client).to receive(:edition).with(provider, second, catalog: true).once.ordered.and_return(alternate)
    expect(client).to receive(:edition).with(provider, album, catalog: true).once.ordered.and_return(soundtrack)
    expect(client).to receive(:edition).with(provider, malformed, catalog: true).twice.and_return(incomplete)

    verifier = described_class.new(client, provider)
    evidence = verifier.call([ id ], retained: [])
    publications = evidence.fetch("recording_publications")
    history = publications.fetch(id)
    expect(history.fetch("edition_errors").keys).to contain_exactly(first, malformed)
    expect(history.fetch("verified_publications").pluck("id", "precedence"))
      .to eq([ [ second, "uncertain" ], [ album, "later" ] ])
    expect(evidence.fetch("construction_editions").pluck("id")).to contain_exactly(second, album)
    expect(CanonicalCatalog::ReviewedConstruction.for(double(evidence:), id).map { |proposal| proposal.construction.base.slots.size })
      .to contain_exactly(1, 34)
    expect(Release.count).to eq(0)

    retry_evidence = verifier.call([ id ], retained: evidence.fetch("construction_editions"), previous: publications)
    expect(retry_evidence.fetch("construction_editions").pluck("id")).to contain_exactly(second, album)
  end

  it "keeps overlapping dates open and identifies a later compilation using edition membership" do
    original = narrow_stairs_editions.find { |row| row["id"] == NarrowStairsFixture::ORIGINAL }
    id = NarrowStairsFixture::RECORDING
    soundtrack = original.merge("id" => SecureRandom.uuid, "title" => "Soundtrack", "date" => "2008-05",
      "release-group" => { "id" => SecureRandom.uuid, "title" => "Soundtrack", "first-release-date" => "2008-05",
        "primary-type" => "Other", "secondary-types" => [ "Soundtrack" ] })
    compilation = original.merge("id" => SecureRandom.uuid, "title" => "Compilation", "date" => "2009",
      "release-group" => { "id" => SecureRandom.uuid, "title" => "Compilation", "first-release-date" => "2009",
        "primary-type" => "Album", "secondary-types" => [ "Compilation" ] })
    rows = [ original, soundtrack, compilation ]
    evidence = checked_history([ id ], { id => rows.reverse }, rows)
    expect(evidence.dig("recording_publications", id, "verified_publications").pluck("id", "precedence"))
      .to eq([ [ soundtrack["id"], "uncertain" ], [ original["id"], "uncertain" ], [ compilation["id"], "later" ] ])

    soundtrack["date"] = soundtrack["release-group"]["first-release-date"] = "2007-08-01"
    evidence = checked_history([ id ], { id => rows }, rows)
    expect(evidence.dig("recording_publications", id, "verified_publications").pluck("precedence"))
      .to eq(%w[earliest later later])
  end

  it "does not mistake an incomplete browse for a complete recording history" do
    id = NarrowStairsFixture::RECORDING
    client = Clients::Musicbrainz.new
    allow(client).to receive(:verify_recording).with(provider, id, catalog: true).and_return("data" => { "id" => id })
    params = { fmt: "json", recording: id, inc: "release-groups+media", limit: 25 }
    row = narrow_stairs_editions.first
    expect(provider).to receive(:get).with(:musicbrainz, "/ws/2/release", params:) do |*_, &project|
      { "data" => project.call("release-count" => 2, "release-offset" => 0, "releases" => [ row ]) }
    end
    expect(provider).to receive(:get).with(:musicbrainz, "/ws/2/release", params: params.merge(offset: 1)) do |*_, &project|
      { "data" => project.call("release-count" => 2, "release-offset" => 1, "releases" => []) }
    end
    allow(client).to receive(:collection_editions).and_return([ row ])
    allow(client).to receive(:edition).with(provider, row.fetch("id"), catalog: true).and_return(row)
    evidence = described_class.new(client, provider).call([ id ], retained: [])
    history = evidence.dig("recording_publications", id)
    expect(history).to include("appearance_browse_incomplete" => true, "derivation" => described_class::DERIVATION)
    expect(history["appearances"].pluck("id")).to include(row.fetch("id"))
  end

  it "uses the actual result count as the next browse offset" do
    id = NarrowStairsFixture::RECORDING
    params = { fmt: "json", recording: id, inc: "release-groups+media", limit: 25 }
    first, second, third = narrow_stairs_editions
    expect(provider).to receive(:get).with(:musicbrainz, "/ws/2/release", params:) do |*_, &project|
      { "data" => project.call("release-count" => 3, "release-offset" => 0, "releases" => [ first, second ]) }
    end
    expect(provider).to receive(:get).with(:musicbrainz, "/ws/2/release", params: params.merge(offset: 2)) do |*_, &project|
      { "data" => project.call("release-count" => 3, "release-offset" => 2, "releases" => [ third ]) }
    end

    expect(Clients::Musicbrainz.new.recording_releases(provider, id, limit: 25).pluck("id")).to eq([ first, second, third ].pluck("id"))
  end

  it "retains a verified original on an optional 503 and reuses it when the investigation resumes" do
    id = NarrowStairsFixture::RECORDING
    original = narrow_stairs_editions.find { |edition| edition["id"] == NarrowStairsFixture::ORIGINAL }
    later = narrow_stairs_editions.find { |edition| edition["id"] == NarrowStairsFixture::LATER }
    group = NarrowStairsFixture::GROUP
    rows = [ original, later ]
    allow(client).to receive(:verify_recording).with(provider, id, catalog: true).and_return("data" => { "id" => id })
    allow(client).to receive(:recording_releases).with(provider, id, limit: 25).and_return(rows)
    allow(client).to receive(:collection_editions).with(provider, group, limit: 25).and_return(rows)
    allow(client).to receive(:edition).with(provider, later.fetch("id"), catalog: true)
      .and_raise(RecordingResolution::ProviderError.new("MusicBrainz unavailable", http_status: 503, retry_at: 30.seconds.from_now))

    first = described_class.new(client, provider).call([ id ], retained: [ original ])
    history = first.fetch("recording_publications").fetch(id)
    expect(history["original_groups"]).to eq([ group ])
    expect(history["optional_error"]).to include("http_status" => 503)
    expect(first["construction_editions"]).to eq([ original ])

    allow(client).to receive(:edition).with(provider, later.fetch("id"), catalog: true).and_return(later)
    recovered = described_class.new(client, provider).call([ id ], retained: first.fetch("construction_editions"))
    expect(recovered.dig("recording_publications", id)).not_to have_key("optional_error")
    expect(recovered["construction_editions"]).to contain_exactly(original, later)
    expect(client).not_to have_received(:edition).with(provider, original.fetch("id"), catalog: true)
  end

  it "lets an HTTP 503 reach the existing worker retry instead of fabricating an original" do
    id = NarrowStairsFixture::RECORDING
    allow(client).to receive(:verify_recording).with(provider, id, catalog: true).and_return("data" => { "id" => id })
    allow(client).to receive(:recording_releases).with(provider, id, limit: 25)
      .and_raise(RecordingResolution::ProviderError.new("musicbrainz throttled (503)", http_status: 503, retry_at: 1.minute.from_now))
    expect do
      described_class.new(client, provider).call([ id ], retained: [])
    end.to raise_error(RecordingResolution::ProviderError, /503/)
  end
end
