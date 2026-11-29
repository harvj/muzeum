module CanonicalCatalog
  class SiblingProposal
    REVIEWED_PUBLICATIONS = JSON.parse(Rails.root.join("config/reviewed_catalog_publications.json").read).freeze

    attr_reader :source, :slots, :exclusions

    def self.for(construction, evidence)
      histories = evidence.fetch("additional_recording_publications", {})
      optional = construction.optional_additions.index_by { |slot| slot.fetch(:source_recording_mbid) }
      construction.appearances.filter_map do |appearance|
        next unless expanded?(appearance)

        reviewed = REVIEWED_PUBLICATIONS.fetch(appearance.fetch("id"), {})
        new(appearance, optional, reviewed, histories)
      end.reject { |proposal| proposal.slots.empty? && proposal.exclusions.empty? }
    end

    def self.expanded?(edition)
      edition["disambiguation"].to_s.match?(/\b(?:deluxe|expanded|bonus)\b/i)
    end

    def initialize(source, optional, reviewed, histories)
      @source = source
      @slots = []
      @exclusions = []
      @publication_sources = []
      bonus_ids = source.fetch("bonus_program_track_mbids")
      source.fetch("additional_tracks").select { |track| bonus_ids.include?(track["track_mbid"]) }.each do |track|
        id = track.fetch("recording_mbid")
        slot = optional[id]
        captured = reviewed.fetch(id, {})
        history = histories.fetch(id, captured)
        @publication_sources.concat(Array(captured["review_sources"]))
        earliest = history.fetch("earliest_publication", {})
        date = source.fetch("date")
        counterparts = history.fetch("publication_counterparts", {})
        known_counterparts = Array(captured.dig("publication_counterparts", "matches")) | Array(counterparts["matches"])
        possible_earlier = known_counterparts.any? do |match|
          match["first-release-date"].blank? || match["first-release-date"] < date
        end
        if earliest["date"].present? && earliest["date"] < date
          exclusions << [ track, "Earlier verified appearance on #{earliest.fetch('title')}." ]
        elsif !slot || slot[:edition_mbid] != source["id"]
          exclusions << [ track, "A distinct later-edition recording identity has not been verified." ]
        elsif possible_earlier
          exclusions << [ track, "An earlier recording candidate needs identity review." ]
        elsif counterparts["complete"] && history["browse_complete"] && !history["incomplete"] && history.dig("exact_recording", "id") == id &&
            earliest.values_at("id", "date") == source.values_at("id", "date")
          slots << slot
        else
          exclusions << [ track, "Original publication research is incomplete." ]
        end
      end
      source.fetch("uncertain_tracks").select { |track| bonus_ids.include?(track["track_mbid"]) }.each do |track|
        exclusions << [ track, "A distinct later-edition recording identity has not been verified." ]
      end
    end

    def publication_sources
      @publication_sources.uniq
    end

    def title
      base = RecordingResolution::DiscoveryTitle.album_base(source.fetch("title"))
      "#{base} (#{source.fetch('disambiguation').split.map(&:capitalize).join(' ')})"
    end
  end
end
