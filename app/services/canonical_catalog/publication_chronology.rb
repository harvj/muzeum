module CanonicalCatalog
  class PublicationChronology
    def initialize(assertions)
      @assertions = assertions.uniq.select { |assertion| EffectiveReleaseDate.new(assertion["date"]).first_day }
    end

    def evidence
      dated = @assertions.map { |assertion| EffectiveReleaseDate.new(assertion.fetch("date")) }
      boundary = dated.map(&:last_day).min
      possible = dated.select { |date| date.first_day <= boundary }
      preferred = possible.min_by { |date| [ -date.iso.length, date.first_day ] }
      precedence = preferred && (possible.map(&:iso).uniq.one? || possible.all? do |date|
        date.iso == preferred.iso || preferred.last_day < date.first_day
      end)
      { "assertions" => @assertions, "display_date" => preferred&.iso,
        "earliest_known_precise_date" => dated.select { |date| date.iso.length == 10 }.map(&:iso).min,
        "precedence_established" => !!precedence }
    end

    def self.assertion(data)
      data.slice("id", "date", "status", "country", "release-events")
    end

    def self.refine!(release, assessment:, expected:)
      Release.transaction do
        release.lock!
        current_date = EffectiveReleaseDate.for(release).iso
        raise Store::Unverified, "Canonical publication date changed" unless current_date == expected

        tracklist = RecordingResolution::ReleaseTracklist.new(release)
        editions = Array(assessment.evidence["construction_editions"]).select do |data|
          data.dig("release-group", "id") == release.release_group_mbid && release.release_group_mbid.present?
        end
        base_data = editions.find { |data| data["id"] == tracklist.evidence.fetch("edition_mbid") }
        raise Store::Unverified, "The core edition is absent from the retained evidence" unless base_data

        base = Edition.new(base_data, base_data.fetch("id"))
        unless base.slots.map { |slot| slot.values_at(:medium, :position, :source_recording_mbid) } ==
            tracklist.slots.map { |slot| [ slot.medium, slot.position, slot.evidence_recording_mbid ] }
          raise Store::Unverified, "The retained core program differs from the canonical program"
        end
        checked = editions.filter_map do |data|
          Edition.new(data, data.fetch("id"))
        rescue Store::Unverified
          nil
        end
        construction = Construction.new(checked, base:, verified_bases: [ base ])
        history = CatalogRevision.where(entity_type: "Release", entity_id: release.id)
        previous = history.order(id: :desc).pick(:evidence) || {}
        chronology = new(construction.chronology_assertions + Array(previous.dig("publication_chronology", "assertions"))).evidence
        date = chronology.fetch("display_date")
        return chronology if date.blank? || date == current_date
        unless current_date.blank? || EffectiveReleaseDate.new(date).first_day <= EffectiveReleaseDate.new(current_date).last_day
          raise Store::Unverified, "Later evidence does not refine the canonical publication date"
        end

        request = CatalogImport.create!(kind: "release_publication_chronology", entity_id: release.id, state: "imported",
          due_at: Time.current, context: { "assessment_id" => assessment.id })
        fields = %w[release_year release_month release_day].zip(date.split("-").map(&:to_i)).to_h
        release.update!(fields)
        history.create!(catalog_import: request, evidence: {
          "verified_fields" => previous.fetch("verified_fields", {}).merge(fields),
          "previous_publication_date" => current_date, "publication_chronology" => chronology,
          "assessment_id" => assessment.id })
        chronology
      end
    end
  end
end
