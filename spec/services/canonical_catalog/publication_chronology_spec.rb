require "rails_helper"
require_relative "../../support/catalog_fixtures"

RSpec.describe CanonicalCatalog::PublicationChronology do
  let(:session) { CatalogFixtures::Session.new }

  it "records precision and uncertainty separately from the admitted source edition and refines in place" do
    source = session.edition.merge("date" => "2020")
    precise = source.merge("date" => "2020-06-12", "id" => SecureRandom.uuid)
    later = source.merge("date" => "2021-11-02", "id" => SecureRandom.uuid)
    single = source.merge("date" => "2020-05-02", "id" => SecureRandom.uuid,
      "release-group" => source["release-group"].merge("id" => SecureRandom.uuid, "primary-type" => "Single"))
    editions = [ source, precise, later ].map { |data| CanonicalCatalog::Edition.new(data, data["id"]) }
    base = editions.first
    construction = CanonicalCatalog::Construction.new(editions, base:, verified_bases: [ base ])
    history = described_class.new(construction.chronology_assertions).evidence
    expect(history).to include("display_date" => "2020-06-12", "precedence_established" => false)

    request = CatalogImport.create!(kind: "release", entity_id: 1, due_at: Time.current)
    release = CanonicalCatalog::Store.new(request, session).release(source, base.slots)
    tracklist = RecordingResolution::ReleaseTracklist.new(release)
    original_slots = release.catalog_track_slots.pluck(:id, :recording_id, :track_mbid)
    expect(EffectiveReleaseDate.for(release).iso).to eq("2020")

    assessment = Struct.new(:id, :evidence).new(12, { "construction_editions" => [ source, single, later, precise ] })
    expect { described_class.refine!(release, assessment:, expected: "2020") }.not_to change(RecordingResolution::Decision, :count)
    expect(EffectiveReleaseDate.for(release.reload).iso).to eq("2020-06-12")
    expect(release.catalog_track_slots.pluck(:id, :recording_id, :track_mbid)).to eq(original_slots)
    expect(RecordingResolution::ReleaseTracklist.new(release).source_date).to eq("2020")
    expect(RecordingResolution::ReleaseTracklist.new(release).revision.id).to eq(tracklist.revision.id)
    expect { described_class.refine!(release, assessment:, expected: "2020") }.to raise_error(CanonicalCatalog::Store::Unverified)
  end

  it "retains the older year when the only precise evidence describes a later edition" do
    result = described_class.new([ { "date" => "1995" }, { "date" => "2005-01-01" } ]).evidence
    expect(result).to include("display_date" => "1995", "earliest_known_precise_date" => "2005-01-01",
      "precedence_established" => true)
  end
end
