require "rails_helper"
require_relative "../../support/catalog_fixtures"

RSpec.describe "Bounded complementary publication recovery" do
  # The replay varies the obstacles without depending on live catalog records.
  [
    [ "Fly With the Wind", "Atlantic Suite", "Atlantic Suite", 6, false ],
    [ "Geek Stink Breath", "Basement (25th Anniversary Deluxe Edition)", "Basement", 12, false ],
    [ "Is This Thing On?", "Rêverie", "Rêverie", 5, true ],
    [ "Tom Sawyer", "Orbit (2011 Remaster)", "Orbit", 8, true ],
    [ "Cities on Flame", "Solar Cult", "Sölar Cult", 8, false ]
  ].each do |label, caption, album, compilation_count, live_only|
    it "progresses after an unavailable preferred edition in the #{label} pattern" do
      data = CatalogFixtures::Session.new.edition
      group = data["release-group"].merge("title" => album)
      original = data.merge("title" => album, "release-group" => group)
      partial_date = caption != album && !RecordingResolution::DiscoveryTitle.match?(RecordingResolution::DiscoveryTitle.album_base(caption), album)
      alternative = original.merge("id" => SecureRandom.uuid, "date" => (partial_date ? "2020" : original["date"]))
      recording = original["media"].first["tracks"].first["recording"]
      id = recording.fetch("id")
      later = compilation_count.times.map do |index|
        title = "Later Anthology #{index + 1}"
        original.merge("id" => SecureRandom.uuid, "title" => title, "date" => "2024",
          "release-group" => group.merge("id" => SecureRandom.uuid, "title" => title, "first-release-date" => "2024",
            "secondary-types" => [ "Compilation" ]))
      end
      initial = if live_only
        [ recording.merge("id" => SecureRandom.uuid, "disambiguation" => "live in Victoria") ]
      else
        [ recording.merge("releases" => [ original.except("media") ]) ]
      end
      surface = RecordingResolution::RealCorpusEvaluation::Observation.new(artist: "Night Lines", album: caption, track: "Signals")
      session = double(provenance: [])
      client = instance_double(Clients::Musicbrainz)
      discovery = RecordingResolution::EditionDiscovery.new(client, session)
      allow(client).to receive(:release_candidates).and_return([ original.except("media"), alternative.except("media") ])
      allow(client).to receive(:collection_editions).with(session, group["id"], limit: 25)
        .and_return([ original.except("media"), alternative.except("media") ])
      allow(client).to receive(:edition).with(session, original["id"], catalog: true)
        .and_raise(RecordingResolution::ProviderError.new("busy", http_status: 503))
      allow(client).to receive(:edition).with(session, alternative["id"], catalog: true).and_return(alternative)
      found = discovery.call(surface, initial, checked: nil, attempted: nil, search: true, origins: false,
        version_conflict: live_only, retry_ids: [ original["id"] ])
      expect(found.pluck("id")).to include(id)
      expect(discovery.construction_editions).to have_key(alternative["id"])

      expect(client).to receive(:verify_recording).with(session, id, catalog: true).once.and_return("data" => recording)
      expect(client).to receive(:recording_releases).with(session, id, limit: 25).once
        .and_return(later.map { |edition| edition.except("media") } + [ original.except("media") ])
      allow(client).to receive(:collection_editions).with(session, anything, limit: 25) do |_, group_id|
        (later + [ original, alternative ]).select { |edition| edition.dig("release-group", "id") == group_id }
      end
      later.each do |edition|
        allow(client).to receive(:edition).with(session, edition["id"], catalog: true).and_return(edition)
      end
      origins = RecordingResolution::RecordingOrigins.new(client, session)
      retained = partial_date ? [] : discovery.construction_editions.values
      first = origins.call([ id ], retained:, album: caption)
      histories = first.fetch("recording_publications")
      initial_history = histories.fetch(id)
      expect(initial_history["original_groups"]).to include(group["id"])
      expect(initial_history["pending_groups"]).to include(group["id"])
      expect(initial_history.fetch("edition_attempts").fetch(original["id"])).to eq(1)
      expect(initial_history.fetch("completed_groups").size).to be <= 3
      expect(initial_history.fetch("verified_publications").find { |row| row["id"] == alternative["id"] })
        .to include("precedence" => "uncertain")

      allow(client).to receive(:edition).with(session, original["id"], catalog: true).and_return(original)
      expect(client).not_to receive(:edition).with(session, alternative["id"], catalog: true)
      expect(client).not_to receive(:collection_editions).with(session, group["id"], limit: 25)
      next_run = origins.call([ id ], retained: first.fetch("construction_editions"), previous: histories, album: caption)
      result = next_run.dig("recording_publications", id)
      expect(result["original_groups"]).to include(group["id"])
      expect(result["pending_groups"]).not_to include(group["id"])
      expect(result["completed_groups"].size).to be > initial_history["completed_groups"].size
      expect(Release.count).to eq(0)
    end
  end
end
