module AdditionalRecordingFixture
  def seed_additional_recording_release
    evidence = JSON.parse(Rails.root.join("spec/fixtures/musicbrainz/release_provenance/songs-ohia.json").read)
    candidate = evidence.fetch("candidates").sole.fetch("id")
    proposal = CanonicalCatalog::ReviewedConstruction.for(Struct.new(:evidence).new(evidence), candidate).sole
    construction = proposal.construction
    edition = construction.base.data
    request = CatalogImport.create!(kind: "release_construction", state: "imported", entity_id: 0, due_at: Time.current)
    store = CanonicalCatalog::Store.new(request, Struct.new(:provenance).new([]))
    release = Release.transaction do
      store.release(edition, construction.base.slots, strict_collection: true, checked_editions: construction.appearances)
    end
    source = construction.appearances.flat_map { |appearance| appearance.fetch("additional_tracks") }.find { |track| track.fetch("title") == "Greenbrier" }
    [ release, edition, source.fetch("recording_mbid"), evidence.fetch("construction_editions").find { |row| row.fetch("date") == "2004" } ]
  end
end
