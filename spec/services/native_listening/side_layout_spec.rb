require "rails_helper"

RSpec.describe NativeListening::SideLayout do
  it "matches edition track identities and retains differing layouts for the same core program" do
    group = SecureRandom.uuid
    release = Release.create!(title: "Side fixture", catalog_verified_at: Time.current, release_group_mbid: group)
    slots = 4.times.map do |index|
      recording = Recording.create!(title: "Track #{index}", mbid: SecureRandom.uuid)
      release.catalog_track_slots.create!(title: recording.title, recording:, medium: 1, position: index + 1)
    end
    make_edition = lambda do |numbers|
      tracks = slots.zip(numbers).map do |slot, number|
        { "position" => slot.position, "number" => number, "recording" => { "id" => slot.recording.mbid } }
      end
      { "id" => SecureRandom.uuid, "title" => release.title, "release-group" => { "id" => group },
        "media" => [ { "format" => "Vinyl", "position" => 1, "tracks" => tracks } ] }
    end
    work = CatalogImport.create!(kind: described_class::KIND, entity_id: release.id, state: "imported", due_at: Time.current)
    [ %w[A1 A2 B1 B2], %w[A1 B1 B2 B3] ].each do |numbers|
      evidence = described_class.derive(release, make_edition.call(numbers))
      CatalogRevision.create!(entity_type: described_class::TYPE, entity_id: release.id, catalog_import: work, evidence:)
    end
    expect(described_class.for(release, slots).map { |layout| layout["sides"]["A"] }).to eq([
      [ slots.first.id ], slots.first(2).map(&:id)
    ])
    bad_edition = make_edition.call(%w[A1 A2 B1 B2])
    bad_edition["media"].first["tracks"].first["recording"]["id"] = SecureRandom.uuid
    expect(described_class.derive(release, bad_edition)).to be_nil
    expect(release.catalog_track_slots.order(:position).map(&:id)).to eq(slots.map(&:id))
  end
end
