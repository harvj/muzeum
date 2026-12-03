module CanonicalCatalog
  class Construction
    attr_reader :base, :appearances, :additional_slots, :additional_tracks, :chronology_assertions

    EDITION_VARIANT = /\b(?:deluxe|expanded|bonus|reissue|remaster(?:ed)?|anniversary)\b/i

    def self.originals(editions)
      TrackComparison.corroborate_companion_editions(editions)
      originals = editions.select do |edition|
        next edition.reviewed_standard_program? if edition.standard_program_review

        data = edition.data
        title_variant = data["title"].to_s != RecordingResolution::DiscoveryTitle.album_base(data["title"])
        Edition.original_context?(data) && !title_variant && !data["disambiguation"].to_s.match?(EDITION_VARIANT)
      end

      groups = ConfigurationEvidence.group(originals.sort_by { |edition| edition.data.fetch("id") }) do |edition, other|
        ConfigurationEvidence.same_program?(edition, other) ||
          (ConfigurationEvidence.mix(edition.data) == ConfigurationEvidence.mix(other.data) && TrackComparison.equivalent_sequence?(edition.slots, other.slots))
      end

      # An independently verified launch sequence can identify an appended program.
      # An uncertain MBID match does not establish that prefix.
      bases = groups.reject do |group|
        tracks = group.first.slots
        groups.any? do |other|
          shorter = other.first.slots
          shorter.size < tracks.size && group.all? do |edition|
            other.all? do |base|
              prefix = edition.slots.take(shorter.size)
              ConfigurationEvidence.same_sequence?(edition.data, prefix, base.data, base.slots) ||
                (ConfigurationEvidence.mix(edition.data) == ConfigurationEvidence.mix(base.data) && TrackComparison.equivalent_sequence?(prefix, base.slots))
            end
          end
        end
      end
      bases.map do |equivalent|
        equivalent.min_by do |edition|
          data = edition.data
          origin = Array(data["artist-credit"]).filter_map { |credit| credit.dig("artist", "country").presence }.uniq
          [ ConfigurationEvidence.content_rating(data["disambiguation"]) == :clean ? 1 : 0,
            origin.one? && data["country"] == origin.first ? 0 : 1,
            data["country"].blank? || data["country"] == "XW" ? 1 : 0,
            Array(data["media"]).any? { |medium| medium["format"].present? } ? 0 : 1,
            data["packaging"].presence.in?([ nil, "None", "Unknown" ]) ? 1 : 0,
            data.fetch("id") ]
        end
      end.sort_by { |edition| edition.data.fetch("id") }
    end

    def self.selectable_bases(editions, originals: self.originals(editions))
      return originals unless originals.many?

      originals | editions.select do |edition|
        originals.any? { |original| ConfigurationEvidence.same_program?(original, edition) }
      end
    end

    def self.sequence(edition)
      edition.slots.map { |slot| slot.dig(:recording, "id") }
    end

    def initialize(editions, base: nil, recording_mbid: nil, verified_bases: nil)
      editions = editions.select { |edition| Edition.collection_context?(edition.data) }
      originals = verified_bases || self.class.originals(editions)
      raise Store::Unverified, "The original tracklist remains unverified" if originals.empty?
      if base ? !(verified_bases || self.class.selectable_bases(editions, originals:)).include?(base) : originals.many?
        raise Store::Unverified, "Original tracklists disagree on order or membership"
      end

      @base = base || originals.first
      @chronology_assertions = [ PublicationChronology.assertion(@base.data) ]
      @additional_slots = []
      groups = []
      base_recordings = self.class.sequence(@base).to_set
      @appearances = editions.filter_map do |edition|
        date = edition.data["date"]
        additions, uncertain = [], []
        supports_configuration = ConfigurationEvidence.same_program?(@base, edition)
        if supports_configuration && edition.data.dig("release-group", "id") == @base.data.dig("release-group", "id") &&
            !Edition.mispressing?(edition.data) && !edition.data.values_at("title", "disambiguation").join(" ").match?(EDITION_VARIANT)
          @chronology_assertions << PublicationChronology.assertion(edition.data)
        end
        changed_sources = []
        edition.slots.each_with_index do |slot, index|
          if supports_configuration && slot[:source_recording_mbid] != @base.slots[index][:source_recording_mbid]
            changed_sources << slot_evidence(slot, date).merge("sequence_position" => index + 1)
            next
          end
          next if base_recordings.include?(slot.dig(:recording, "id"))

          comparisons = @base.slots.map { |base_slot| TrackComparison.compare(slot, base_slot) }
          if comparisons.all? { |result| result == :different }
            additions << slot
          elsif !comparisons.include?(:equivalent)
            uncertain << slot
          end
        end
        entries = additions.map do |slot|
          group = groups.find do |existing|
            existing.all? { |item| TrackComparison.compare(item, slot) == :equivalent }
          end
          group ||= [].tap { |item| groups << item }
          group << slot
          evidence = slot_evidence(slot, date).merge("comparison_group" => group.first.dig(:recording, "id"))
          evidence.merge("edition_mbid" => edition.data.fetch("id"), "source_track" => slot.stringify_keys)
        end
        if recording_mbid
          admitted = additions.select { |slot| Array(recording_mbid).include?(slot.dig(:recording, "id")) }
          @additional_slots.concat(admitted.map { |slot| slot.merge(edition_mbid: edition.data.fetch("id"), appearance_date: date) })
        end
        edition.data.slice("id", "title", "date", "country", "status", "packaging", "barcode", "label-info", "release-events",
          "disambiguation", "edition_relationships", "genres", "tags").merge(
          "media" => Array(edition.data["media"]).map { |medium| medium.slice("position", "format", "track-count") },
          "publication_qualification" => CanonicalCatalog::Edition.publication_state(edition.data).to_s,
          "publication_corroboration" => CanonicalCatalog::Edition.publication_corroboration(edition.data),
          "supports_base_configuration" => supports_configuration,
          "source_variants" => changed_sources,
          "track_count" => edition.slots.size,
          "expanded_program" => (edition.slots.map { |slot| slot.except(:recording).stringify_keys } if entries.any?),
          "uncertain_tracks" => uncertain.map { |slot| slot_evidence(slot, date) },
          "additional_tracks" => entries
        )
      end.sort_by { |appearance| appearance.values_at("date", "id") }
      @additional_tracks = @appearances.flat_map { |appearance| appearance.fetch("additional_tracks") }
        .group_by { |track| track.fetch("comparison_group") }.values
    end

    def optional_additions
      @optional_additions ||= begin
        required_ids = additional_slots.map { |slot| slot.dig(:recording, "id") }
        candidates = additional_tracks.flatten.map { |track| track.fetch("source_track").symbolize_keys }
        additional_tracks.filter_map do |appearances|
          next if appearances.any? { |track| required_ids.include?(track.fetch("recording_mbid")) }

          source = appearances.find { |track| later_appearance?(track) }
          next unless source

          slot = source.fetch("source_track").symbolize_keys
          next if candidates.any? { |other| TrackComparison.compare(slot, other) == :uncertain }

          slot.merge(edition_mbid: source.fetch("edition_mbid"), appearance_date: source.fetch("edition_appearance_date"))
        end
      end
    end

    private

    def later_appearance?(track)
      base_date = base.data.fetch("date")
      date = track.fetch("edition_appearance_date")
      date > base_date && !date.start_with?("#{base_date}-")
    end

    def slot_evidence(slot, date)
      { "recording_mbid" => slot.dig(:recording, "id"), "track_mbid" => slot.fetch(:track_mbid), "title" => slot.fetch(:title),
        "medium" => slot.fetch(:medium), "position" => slot.fetch(:position),
        "edition_appearance_date" => date, "version" => slot.dig(:recording, "disambiguation").presence,
        "provider_first_release_date" => slot.dig(:recording, "first-release-date") }.compact
    end
  end
end
